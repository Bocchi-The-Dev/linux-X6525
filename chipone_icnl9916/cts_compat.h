/* SPDX-License-Identifier: GPL-2.0 */
#include <linux/gpio.h>
#include <linux/gpio/consumer.h>
#include <linux/of.h>
#include <linux/string.h>

static inline int of_get_named_gpio(const struct device_node *np, const char *name, int idx)
{
	char con[64];
	struct gpio_desc *d;
	char *s;
	int gpio;

	strscpy(con, name, sizeof(con));
	s = strstr(con, "-gpio");
	if (s)
		*s = 0;
	d = fwnode_gpiod_get_index(of_fwnode_handle(np), con, idx, GPIOD_ASIS, name);
	if (IS_ERR(d))
		return PTR_ERR(d);
	gpio = desc_to_gpio(d);
	gpiod_put(d);
	return gpio;
}
