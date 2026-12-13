#!/usr/bin/env python3
"""Contact sheet of the views captured by tools/preview/weapon_stage.gd.

Usage: python3 -I tools/preview/make_sheet.py <frames_dir> <out.jpg> --views N [--cols C] [--title TEXT] [--width PX]
                                               [--hold 3] [--warmup 4] [--offset 0] [--labels a,b,c]
Keeps the last frame of each view (Godot Movie Maker frames, one view = `hold` frames after `warmup`).
"""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def main() -> int:
	parser = argparse.ArgumentParser()
	parser.add_argument("frames")
	parser.add_argument("out")
	parser.add_argument("--views", type=int, required=True)
	parser.add_argument("--cols", type=int, default=4)
	parser.add_argument("--title", default="")
	parser.add_argument("--width", type=int, default=2400)
	parser.add_argument("--hold", type=int, default=6)
	parser.add_argument("--warmup", type=int, default=6)
	parser.add_argument("--offset", type=int, default=-1)
	parser.add_argument("--labels", default="")
	parser.add_argument("--crop-aspect", type=float, default=0.0, help="keep the centre of each frame at this width / height")
	args = parser.parse_args()
	frames = Path(args.frames)
	labels = args.labels.split(",") if args.labels else []
	images = []
	for k in range(args.views):
		index = args.warmup + k * args.hold + args.hold - 1 + args.offset
		image = Image.open(frames / f"frame{index:08d}.png").convert("RGB")
		if args.crop_aspect > 0.0:
			keep = round(image.height * args.crop_aspect)
			left = (image.width - keep) // 2
			image = image.crop((left, 0, left + keep, image.height))
		images.append(image)
	cols = min(args.cols, args.views)
	rows = (args.views + cols - 1) // cols
	cell_w = args.width // cols
	cell_h = round(images[0].height * cell_w / images[0].width)
	title_h = 56 if args.title else 0
	sheet = Image.new("RGB", (cell_w * cols, cell_h * rows + title_h), (24, 24, 25))
	draw = ImageDraw.Draw(sheet)
	try:
		font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 26)
		small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 20)
	except OSError:
		font = small = ImageFont.load_default()
	if args.title:
		draw.text((16, 12), args.title, fill=(235, 235, 230), font=font)
	for k, image in enumerate(images):
		x, y = (k % cols) * cell_w, (k // cols) * cell_h + title_h
		sheet.paste(image.resize((cell_w, cell_h), Image.LANCZOS), (x, y))
		if k < len(labels) and labels[k]:
			draw.text((x + 12, y + 8), labels[k], fill=(235, 235, 230), font=small)
	Path(args.out).parent.mkdir(parents=True, exist_ok=True)
	sheet.save(args.out, quality=90)
	print(args.out, sheet.size)
	return 0


if __name__ == "__main__":
	raise SystemExit(main())
