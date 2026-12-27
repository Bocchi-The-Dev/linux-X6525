// SPDX-License-Identifier: GPL-2.0
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/libfdt.h>
#include <linux/sizes.h>
#include <linux/string.h>

#include "x6525_dtb.h"

void __init x6525_handoff(void *lk, int capacity);

static u8 x6525_work[SZ_128K] __initdata __aligned(8);

static void __init x6525_reserve(void *fdt, u64 start, u64 end)
{
	int parent = fdt_path_offset(fdt, "/reserved-memory");
	fdt64_t reg[2];
	char name[32];
	int node;

	if (parent < 0 || start >= end)
		return;
	snprintf(name, sizeof(name), "lk@%llx", start);
	node = fdt_add_subnode(fdt, parent, name);
	if (node < 0)
		return;
	reg[0] = cpu_to_fdt64(start);
	reg[1] = cpu_to_fdt64(end - start);
	fdt_setprop(fdt, node, "reg", reg, sizeof(reg));
	node = fdt_subnode_offset(fdt, fdt_path_offset(fdt, "/reserved-memory"), name);
	fdt_setprop_empty(fdt, node, "no-map");
}

static void __init x6525_copy_reserved(const void *lk, void *fdt)
{
	int parent = fdt_path_offset(lk, "/reserved-memory");
	u64 start, end, pool = 0, pool_end = 0;
	const fdt32_t *reg;
	int node, len, i;

	if (parent < 0)
		return;

	/*
	 * The Wi-Fi bounce buffer must stay mapped, but it sits inside a
	 * region that LK reserves. Cut it out of LK's reservation.
	 */
	node = fdt_node_offset_by_compatible(fdt, -1, "restricted-dma-pool");
	reg = node < 0 ? NULL : fdt_getprop(fdt, node, "reg", &len);
	if (reg && len >= 16) {
		pool = (u64)fdt32_to_cpu(reg[0]) << 32 | fdt32_to_cpu(reg[1]);
		pool_end = pool + ((u64)fdt32_to_cpu(reg[2]) << 32 | fdt32_to_cpu(reg[3]));
	}

	fdt_for_each_subnode(node, lk, parent) {
		reg = fdt_getprop(lk, node, "reg", &len);
		if (!reg || fdt_getprop(lk, node, "reusable", NULL))
			continue;
		for (i = 0; i + 4 <= len / 4; i += 4) {
			start = (u64)fdt32_to_cpu(reg[i]) << 32 | fdt32_to_cpu(reg[i + 1]);
			end = start + ((u64)fdt32_to_cpu(reg[i + 2]) << 32 | fdt32_to_cpu(reg[i + 3]));
			if (start < pool_end && pool < end) {
				x6525_reserve(fdt, start, pool);
				x6525_reserve(fdt, pool_end, end);
			} else {
				x6525_reserve(fdt, start, end);
			}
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
