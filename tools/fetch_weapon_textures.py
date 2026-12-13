#!/usr/bin/env python3
"""Download the CC0 texture sets of the modelled weapons (phase 2b), with pinned SHA-256 sums.

Usage: python3 -I tools/fetch_weapon_textures.py <raw_dir>      (use scratchpad/raw_assets)

Step 1 of the weapon chain (docs/ASSET_PIPELINE.md section 3.7). Every set is an ambientCG material
(CC0), 1K JPG. The zip files are kept in <raw_dir>/weapons/ (ignored by Git, with a .gdignore so that
Godot does not import them) and extracted next to them, only the maps the project uses. A sum that
changes stops the script: the source moved, read its licence again before updating the pin.
Requests carry the User-Agent `asset-fetch/1.0` and no personal data.
"""
import hashlib
import os
import sys
import urllib.request
import zipfile

USER_AGENT = {"User-Agent": "asset-fetch/1.0"}

# ambientCG asset id -> SHA-256 of <id>_1K-JPG.zip (checked 13/12/2026), and what the project uses it for.
SOURCES = {
	"Wood081": ("a194e0bfcbb40882cf4fac0a9f9ef8ec960290656d45381bc7203b55d7379511", "yew (bow staves, crossbow stock)"),
	"Wood063": ("a85972ba8ee8190c459a10dc7e5dcf9820716257c80e16dc424518e1c2ad6dac", "walnut (crossbow stock, cranequin handle)"),
	"Wood090A": ("bb01c66af32d6b189aea56d6c4e533555038032c335f784241adca656138e245", "ash (shafts, hafts) and horn (graded)"),
	"Wood049": ("74ec51bcf5ddfc2e9af6205dc5cbcc90ad51c22117e013ff8b1c7258f8ecbc69", "oak (grips, mace and axe wood)"),
	"Wood094": ("85f79a5f414859adafa9c799db01decd92a73332172abf63015ddd6f21c37a65", "painted limewood (shield and pavise faces)"),
	"Metal054A": ("7269aa9e54736bcc211ff32425d32c51a262b0dbcb93e6dd709daadb6136fb12", "polished steel (blades, heads)"),
	"Metal038": ("804a0e45cc923c71277f89b7e1a7b95bd8786899254e43692eb781b8c3981aae", "dark patinated iron (prod, stirrup, fittings)"),
	"Leather028": ("b03e5481f239fa4386380e07a61fa114f515a4d789e4fc1cca862a268384fea1", "dark leather (grips, straps)"),
	"Leather029": ("51500ff6ca3d9a7e7b06b34f4f7ac4d45fc607e9dacabd4b4a14ba2cc5514d81", "tan leather (arrow bag, shield covering)"),
	"Fabric032": ("d52dff13a089a05cbf53f4790eb7059742eb76c6927f584fdaa483eb0059b6f7", "linen and canvas"),
}
MAPS = ("Color", "NormalGL", "Roughness", "Metalness")


def sha256(path: str) -> str:
	digest = hashlib.sha256()
	with open(path, "rb") as source:
		while chunk := source.read(1 << 20):
			digest.update(chunk)
	return digest.hexdigest()


def download(url: str, dest: str) -> None:
	os.makedirs(os.path.dirname(dest), exist_ok=True)
	request = urllib.request.Request(url, headers=USER_AGENT)
	with urllib.request.urlopen(request, timeout=120) as response, open(dest + ".part", "wb") as out:
		while chunk := response.read(1 << 20):
			out.write(chunk)
	os.replace(dest + ".part", dest)


def main() -> int:
	if len(sys.argv) != 2:
		print(__doc__)
		return 2
	raw = os.path.abspath(sys.argv[1])
	os.makedirs(raw, exist_ok=True)
	open(os.path.join(raw, ".gdignore"), "a").close()
	for asset, (pin, use) in SOURCES.items():
		archive = f"{raw}/weapons/{asset}_1K-JPG.zip"
		if not (os.path.exists(archive) and os.path.getsize(archive) > 0):
			download(f"https://ambientcg.com/get?file={asset}_1K-JPG.zip", archive)
		actual = sha256(archive)
		if actual != pin:
			print(f"{asset}: SHA-256 {actual} (pin {pin}): the source changed or the pin is missing, stop.", file=sys.stderr)
			return 1
		target = f"{raw}/weapons/{asset}"
		os.makedirs(target, exist_ok=True)
		with zipfile.ZipFile(archive) as zipped:
			for member in zipped.namelist():
				# Refuse absolute paths and parent traversal from the archive; keep only the maps in use.
				if member.startswith("/") or ".." in member.split("/"):
					raise RuntimeError(f"unsafe path in {archive}: {member}")
				if any(member.endswith(f"_{kind}.jpg") for kind in MAPS):
					with open(os.path.join(target, os.path.basename(member)), "wb") as out:
						out.write(zipped.read(member))
		print(f"{asset}: ok ({use})")
	return 0


if __name__ == "__main__":
	sys.exit(main())
