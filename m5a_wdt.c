// SPDX-License-Identifier: GPL-2.0
/* LK leaves watchdogs running. Same sequence as SprdNoWatchdogDxe in edk2_m5a. */
#include <linux/device/bus.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regmap.h>
#include <linux/spi/spi.h>
#include <linux/workqueue.h>

#define PMIC_WDT_CTRL	0x48
#define PMIC_WDT_LOCK	0x60
#define PMIC_MODULE_EN	0x1808
#define PMIC_RST_STATUS	0x1bac
#define WDT_BITS	(BIT(0) | BIT(1) | BIT(3))

static struct regmap *pmic;
static void __iomem *aon, *wdt;
static struct delayed_work m5a_wdt_work;

static void m5a_wdt_off(struct work_struct *work)
{
	u32 val;

	writel(BIT(30), aon + 0x1008);
	writel(BIT(8), aon + 0x1018);
	val = readl(wdt + 0x08);
	if (val & 0xf) {
		writel(0xe551, wdt + 0x20);
		writel(0, wdt + 0x08);
		writel(0, wdt + 0x20);
		pr_info("m5a_wdt: SoC watchdog off, ctrl was 0x%x\n", val);
	}

	if (!regmap_read(pmic, PMIC_WDT_CTRL, &val) && (val & WDT_BITS)) {
		regmap_write(pmic, PMIC_WDT_LOCK, 0xe551);
		regmap_write(pmic, PMIC_WDT_CTRL, val & ~WDT_BITS);
		regmap_write(pmic, PMIC_WDT_LOCK, 0);
		regmap_update_bits(pmic, PMIC_MODULE_EN, BIT(2), 0);
		pr_info("m5a_wdt: PMIC watchdog off, ctrl was 0x%x\n", val);
	}

	schedule_delayed_work(&m5a_wdt_work, 10 * HZ);
}

static int __init m5a_wdt_init(void)
{
	struct device_node *np = of_find_compatible_node(NULL, NULL, "sprd,sc2730");
	struct device *dev = np ? bus_find_device_by_of_node(&spi_bus_type, np) : NULL;
	u32 status = 0;

	of_node_put(np);
	pmic = dev ? dev_get_regmap(dev, NULL) : NULL;
	aon = ioremap(0x64000000, 0x2000);
	wdt = ioremap(0x644e0000, 0x100);
	if (!pmic || !aon || !wdt) {
		pr_err("m5a_wdt: PMIC or registers not available\n");
		return -ENODEV;
	}
	regmap_read(pmic, PMIC_RST_STATUS, &status);
	pr_info("m5a_wdt: last reset status 0x%x\n", status);
	INIT_DELAYED_WORK(&m5a_wdt_work, m5a_wdt_off);
	m5a_wdt_off(&m5a_wdt_work.work);
	return 0;
}
late_initcall(m5a_wdt_init);
