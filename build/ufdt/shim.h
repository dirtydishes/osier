/* struct fdt_entry_node comes from ABL's EmbeddedPkg/Include/fdt.h, which upstream
 * libfdt lacks. Force-included before libufdt's sources. */
#include <libfdt.h>
struct fdt_entry_node {
	fdt64_t address;
	fdt64_t size;
	struct fdt_entry_node *next;
};
