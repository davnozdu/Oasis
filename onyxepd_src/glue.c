/*
 * glue.c — Module metadata, struct module (__this_module), and modversions CRCs
 * matching kernel 4.19.157-perf-g062d828d2705-dirty (aarch64).
 */

typedef unsigned long u64;

extern int init_module(void);
extern void cleanup_module(void);

struct modversion_info {
    u64 crc;
    char name[56];
};

static const struct modversion_info ____versions[]
    __attribute__((used, section("__versions"), aligned(8))) = {
    { 0x7fb48021UL, "module_layout" },
    { 0x7c32d0f0UL, "printk" },
};

struct module_layout_stub {
    unsigned char pad0[0x18];
    char name[56];
    unsigned char pad1[0x170 - 0x18 - 56];
    int (*init)(void);
    unsigned char pad2[0x310 - 0x178];
    void (*exit)(void);
    unsigned char pad3[0x340 - 0x318];
};

struct module_layout_stub __this_module
    __attribute__((used, visibility("hidden"), section(".gnu.linkonce.this_module"), aligned(64))) = {
    .name = "onyxepd",
    .init = init_module,
    .exit = cleanup_module,
};

static const char __modinfo_vermagic[] __attribute__((used, section(".modinfo"))) =
    "vermagic=4.19.157-perf-g062d828d2705-dirty SMP preempt mod_unload modversions aarch64";
static const char __modinfo_name[] __attribute__((used, section(".modinfo"))) =
    "name=onyxepd";
static const char __modinfo_depends[] __attribute__((used, section(".modinfo"))) =
    "depends=";
