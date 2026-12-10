#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_DIR="$ROOT_DIR/images"
OUTPUT_DIR="$SOURCE_DIR/optimized"

if ! command -v ffmpeg >/dev/null 2>&1; then
    printf 'Error: ffmpeg is required but was not found in PATH.\n' >&2
    exit 1
fi

if ! command -v cwebp >/dev/null 2>&1 && ! ffmpeg -hide_banner -encoders 2>/dev/null | grep 'libwebp' >/dev/null; then
    printf 'Error: install cwebp (for example with `brew install webp`) or use an ffmpeg build with libwebp.\n' >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"
if [[ ! -f "$OUTPUT_DIR/manifest.json" ]]; then
    printf '{}\n' > "$OUTPUT_DIR/manifest.json"
fi

NO_AUDIO_FILES=("mappingbody_3.mp4")
original_total=0
optimized_total=0
temporary_files=()

cleanup() {
    local temporary_file
    for temporary_file in "${temporary_files[@]}"; do
        rm -f "$temporary_file"
    done
}

trap cleanup EXIT

file_size() {
    stat -f '%z' "$1"
}

format_mib() {
    awk -v bytes="$1" 'BEGIN { printf "%.2f MiB", bytes / 1048576 }'
}

should_remove_audio() {
    local candidate
    for candidate in "${NO_AUDIO_FILES[@]}"; do
        if [[ "$candidate" == "$1" ]]; then
            return 0
        fi
    done
    return 1
}

for source in "$SOURCE_DIR"/*.mp4; do
    [[ -f "$source" ]] || continue

    file_name="${source##*/}"
    stem="${file_name%.mp4}"
    output="$OUTPUT_DIR/$file_name"
    poster="$OUTPUT_DIR/$stem.poster.webp"
    output_temp="$OUTPUT_DIR/.$stem.partial.mp4"
    poster_temp="$OUTPUT_DIR/.$stem.poster.partial.webp"
    poster_png="$OUTPUT_DIR/.$stem.poster.partial.png"
    temporary_files+=("$output_temp" "$poster_temp" "$poster_png")

    input_options=(-i "$source")
    poster_input_options=(-i "$source")
    audio_input_index=0

    if [[ "$file_name" == "ARADIA_1.mp4" ]]; then
        raw_video="$(mktemp "${TMPDIR:-/tmp}/optimize-video.XXXXXX")"
        temporary_files+=("$raw_video")
        ffmpeg -hide_banner -loglevel error -y \
            -i "$source" -map 0:v:0 -an -c:v copy \
            -bsf:v h264_mp4toannexb -f h264 "$raw_video"
        input_options=(-f h264 -i "$raw_video" -i "$source")
        poster_input_options=(-f h264 -i "$raw_video")
        audio_input_index=1
    fi

    if should_remove_audio "$file_name"; then
        audio_options=(-an)
    else
        audio_options=(-map "$audio_input_index:a?" -c:a aac -b:a 128k)
    fi

    video_options=(-c:v libx264 -preset medium -crf 28 -pix_fmt yuv420p -movflags +faststart)
    if [[ "$file_name" == "mappingbody_1.mp4" ]]; then
        video_options=(-c:v libx264 -preset medium -crf 28 -maxrate 500k -bufsize 1000k -pix_fmt yuv420p -movflags +faststart)
    fi

    rm -f "$output_temp" "$poster_temp"
    ffmpeg -hide_banner -loglevel error -y \
        "${input_options[@]}" \
        -map 0:v:0 "${audio_options[@]}" \
        -vf "scale='min(1280,iw)':-2" \
        "${video_options[@]}" \
        "$output_temp"

    if command -v cwebp >/dev/null 2>&1; then
        ffmpeg -hide_banner -loglevel error \
            "${poster_input_options[@]}" -ss 1 \
            -frames:v 1 -vf "scale='min(640,iw)':-2" \
            -y "$poster_png"
        cwebp -quiet -q 78 "$poster_png" -o "$poster_temp"
    else
        ffmpeg -hide_banner -loglevel error -y \
            "${poster_input_options[@]}" -ss 1 \
            -frames:v 1 -vf "scale='min(640,iw)':-2" \
            -c:v libwebp -quality 78 -compression_level 6 \
            "$poster_temp"
    fi

    mv -f "$output_temp" "$output"
    mv -f "$poster_temp" "$poster"

    original_size="$(file_size "$source")"
    optimized_size="$(file_size "$output")"
    original_total=$((original_total + original_size))
    optimized_total=$((optimized_total + optimized_size))

    printf '%-28s %10s -> %10s\n' \
        "$file_name" "$(format_mib "$original_size")" "$(format_mib "$optimized_size")"
done

printf '\n%-28s %10s -> %10s\n' \
    'Total MP4' "$(format_mib "$original_total")" "$(format_mib "$optimized_total")"
printf 'Optimized MP4 and WebP posters: %s\n' "$OUTPUT_DIR"
