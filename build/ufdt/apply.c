/*
 * ufdt-apply: apply one overlay to a base device tree the way Qualcomm's ABL does in
 * ApplyOverlay (QcomModulePkg/Library/BootLib/BootLinux.c): ufdt_install_blob, then
 * ufdt_apply_multi_overlay. Built on the build host from ABL's libufdt and U-Boot's
 * libfdt; libufdt prints its own errors.
 * Usage: ufdt-apply <base.dtb> <overlay.dtbo> <merged.dtb>
 * Exit 0 when the overlay applied and the merged tree was written, else 1 (2 on usage
 * or I/O errors).
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include "libufdt.h"
#include "ufdt_overlay.h"

static void *load(const char *path, size_t *size)
{
	FILE *f = fopen(path, "rb");
	long n;
	void *buf;

	if (!f || fseek(f, 0, SEEK_END) || (n = ftell(f)) < 0 || fseek(f, 0, SEEK_SET)) {
		perror(path);
		exit(2);
	}
	buf = malloc(n ? n : 1);
	if (!buf || fread(buf, 1, n, f) != (size_t)n) {
		fprintf(stderr, "%s: read failed\n", path);
		exit(2);
	}
	fclose(f);
	*size = n;
	return buf;
}

int main(int argc, char **argv)
{
	size_t base_size, overlay_size;
	void *base, *overlay;
	struct fdt_header *installed, *merged;
	struct fdt_entry_node node = { 0 };
	FILE *f;

	if (argc != 4) {
		fprintf(stderr, "usage: %s <base.dtb> <overlay.dtbo> <merged.dtb>\n", argv[0]);
		return 2;
	}
	base = load(argv[1], &base_size);
	overlay = load(argv[2], &overlay_size);
	if (fdt_check_header(base) || fdt_totalsize(base) != base_size ||
	    fdt_check_header(overlay) || fdt_totalsize(overlay) != overlay_size) {
		fprintf(stderr, "not a whole flattened device tree\n");
		return 2;
	}
	installed = ufdt_install_blob(base, base_size);
	if (!installed) {
		fprintf(stderr, "ApplyOverlay: Install blob failed\n");
		return 1;
	}
	node.address = (uintptr_t)overlay;
	node.size = overlay_size;
	merged = ufdt_apply_multi_overlay(installed, fdt_totalsize(installed), &node);
	if (!merged) {
		fprintf(stderr, "ApplyOverlay: ufdt apply overlay failed\n");
		return 1;
	}
	f = fopen(argv[3], "wb");
	if (!f || fwrite(merged, 1, fdt_totalsize(merged), f) != fdt_totalsize(merged) ||
	    fclose(f)) {
		perror(argv[3]);
		return 2;
	}
	return 0;
}
