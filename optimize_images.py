#!/usr/bin/env python3
"""Generate responsive WebP variants of the images in ./images."""

import json
from pathlib import Path

from PIL import Image, ImageOps, ImageSequence


ROOT = Path(__file__).resolve().parent
SOURCE_DIR = ROOT / "images"
OUTPUT_DIR = SOURCE_DIR / "optimized"
WIDTHS = (400, 800, 1600)
SUPPORTED_FORMATS = {".avif", ".bmp", ".gif", ".jpeg", ".jpg", ".png", ".tif", ".tiff", ".webp"}
WEBP_QUALITY = 80


def size_kb(byte_count):
    return f"{byte_count / 1024:.1f} KB"


def resized_frame(frame, target_width):
    frame = ImageOps.exif_transpose(frame)
    width = min(target_width, frame.width)
    height = max(1, round(frame.height * width / frame.width))
    return frame.resize((width, height), Image.Resampling.LANCZOS)


def webp_mode(frame):
    return "RGBA" if "A" in frame.getbands() or "transparency" in frame.info else "RGB"


def save_webp(source_path, output_path, target_width):
    with Image.open(source_path) as source:
        animated = getattr(source, "is_animated", False)
        frames = []
        durations = []

        if animated:
            for frame in ImageSequence.Iterator(source):
                frames.append(resized_frame(frame.copy(), target_width).convert(webp_mode(frame)))
                durations.append(frame.info.get("duration", source.info.get("duration", 100)))
        else:
            frames.append(resized_frame(source, target_width).convert(webp_mode(source)))

        output_path.parent.mkdir(parents=True, exist_ok=True)
        save_options = {"format": "WEBP", "quality": WEBP_QUALITY, "method": 6}
        if animated:
            save_options.update(
                save_all=True,
                append_images=frames[1:],
                duration=durations,
                loop=source.info.get("loop", 0),
            )
        frames[0].save(output_path, **save_options)


def main():
    if not SOURCE_DIR.is_dir():
        raise FileNotFoundError(f"Cartella immagini non trovata: {SOURCE_DIR}")

    sources = sorted(
        path
        for path in SOURCE_DIR.rglob("*")
        if path.is_file()
        and path.suffix.lower() in SUPPORTED_FORMATS
        and OUTPUT_DIR not in path.parents
    )
    if not sources:
        print(f"Nessuna immagine supportata trovata in {SOURCE_DIR}")
        return

    original_total = 0
    largest_variant_total = 0
    all_variants_total = 0
    manifest = {}

    for source_path in sources:
        original_size = source_path.stat().st_size
        original_total += original_size
        relative_path = source_path.relative_to(SOURCE_DIR)
        variant_results = []

        with Image.open(source_path) as image:
            original_width, original_height = ImageOps.exif_transpose(image).size

        variant_widths = sorted({min(target_width, original_width) for target_width in WIDTHS})
        variants = {}

        for variant_width in variant_widths:
            output_path = (
                OUTPUT_DIR
                / relative_path.parent
                / f"{relative_path.stem}-{variant_width}w.webp"
            )
            save_webp(source_path, output_path, variant_width)
            output_size = output_path.stat().st_size
            all_variants_total += output_size
            if variant_width == variant_widths[-1]:
                largest_variant_total += output_size

            actual_height = max(1, round(original_height * variant_width / original_width))
            variants[str(variant_width)] = output_path.relative_to(ROOT).as_posix()
            variant_results.append(
                f"{variant_width}w: {size_kb(output_size)} "
                f"({variant_width}x{actual_height}px)"
            )

        manifest[source_path.relative_to(ROOT).as_posix()] = {
            "width": original_width,
            "height": original_height,
            "variants": variants,
        }

        print(
            f"{relative_path} — originale {size_kb(original_size)} "
            f"({original_width}x{original_height}px); "
            + "; ".join(variant_results)
        )

    manifest_path = OUTPUT_DIR / "manifest.json"
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"\nTotale originali: {size_kb(original_total)}")
    print(f"Totale varianti alla larghezza massima disponibile: {size_kb(largest_variant_total)}")
    print(f"Totale di tutte le varianti generate: {size_kb(all_variants_total)}")
    print(f"Output: {OUTPUT_DIR}")


if __name__ == "__main__":
    main()
