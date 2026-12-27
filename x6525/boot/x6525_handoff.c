// SPDX-License-Identifier: GPL-2.0
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/libfdt.h>
#include <linux/sizes.h>
#include <linux/string.h>

#include "x6525_dtb.h"

void __init x6525_handoff(void *lk, int capacity);

static u8 x6525_work[SZ_128K] __initdata __aligned(8);

static void __init x6525_copy_reserved(const void *lk, void *fdt)
{
	int parent = fdt_path_offset(lk, "/reserved-memory");
	int node, len, i, dst, sub;
	const fdt32_t *reg;
	char name[32];

	if (parent < 0)
		return;

	fdt_for_each_subnode(node, lk, parent) {
		reg = fdt_getprop(lk, node, "reg", &len);
		if (!reg || fdt_getprop(lk, node, "reusable", NULL))
			continue;
		for (i = 0; i + 4 <= len / 4; i += 4) {
			dst = fdt_path_offset(fdt, "/reserved-memory");
			if (dst < 0)
				return;
			snprintf(name, sizeof(name), "lk@%x%08x",
				 fdt32_to_cpu(reg[i]), fdt32_to_cpu(reg[i + 1]));
			sub = fdt_add_subnode(fdt, dst, name);
			if (sub < 0)
				continue;
			fdt_setprop(fdt, sub, "reg", &reg[i], 16);
			sub = fdt_subnode_offset(fdt, fdt_path_offset(fdt, "/reserved-memory"), name);
			fdt_setprop_empty(fdt, sub, "no-map");
		}
	}
}

static void __init x6525_set_mac(const void *lk, void *fdt)
{
	int src = fdt_path_offset(lk, "/chosen");
	int dst = fdt_path_offset(fdt, "/chosen");
	const char *args, *p;
	u64 hash = 0xcbf29ce484222325ULL;
	u8 mac[6];
	int i;

	if (src < 0 || dst < 0)
		return;
	args = fdt_getprop(lk, src, "bootargs", NULL);
	p = args ? strstr(args, "androidboot.serialno=") : NULL;
	if (!p)
		return;
	for (p = strchr(p, '=') + 1; *p && *p != ' '; p++)
		hash = (hash ^ (u8)*p) * 0x100000001b3ULL;
	mac[0] = 0x02;
	for (i = 1; i < 6; i++)
		mac[i] = hash >> (i * 8);
	fdt_setprop(fdt, dst, "m5a,mac", mac, sizeof(mac));
}

void __init x6525_handoff(void *lk, int capacity)
{
	void *fdt = x6525_work;
	const void *reg;
	int src, dst, len, i, n;
	u64 addr, size;

	if (!lk || fdt_check_header(lk) ||
	    (fdt_node_check_compatible(lk, 0, "sprd,ums9230") &&
	     fdt_node_check_compatible(lk, 0, "sprd,ums9230-1h10-go")) ||
	    fdt_open_into(x6525_dtb, fdt, sizeof(x6525_work)))
		return;

	src = fdt_node_offset_by_prop_value(lk, -1, "device_type", "memory", 7);
	dst = fdt_path_offset(fdt, "/memory@80000000");
	if (src < 0 || dst < 0)
		return;
	reg = fdt_getprop(lk, src, "reg", &len);
	if (!reg || fdt_setprop(fdt, dst, "reg", reg, len))
		return;

	x6525_copy_reserved(lk, fdt);
	x6525_set_mac(lk, fdt);

	n = fdt_num_mem_rsv(lk);
	for (i = 0; i < n; i++)
		if (!fdt_get_mem_rsv(lk, i, &addr, &size))
			fdt_add_mem_rsv(fdt, addr, size);

	if (fdt_pack(fdt) || fdt_totalsize(fdt) > capacity)
		return;

	memcpy(lk, fdt, fdt_totalsize(fdt));
}
