/*
 * onyx_epd_api.c — Safe kernel module for Onyx BOOX Palma EPD driver internals.
 * Target kernel: 4.19.157-perf-g062d828d2705-dirty (aarch64)
 */

typedef unsigned char u8;
typedef signed char s8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long u64;
typedef unsigned long size_t;

#define EINVAL 22
#define EBUSY  16

#define KERN_INFO "\001" "6"
#define KERN_ERR  "\001" "3"

#define KBASE_PRINTK_OFF 0x000ce928UL
#define SET_MEM_RO_OFF   0x0002b950UL
#define SET_MEM_RW_OFF   0x0002ba78UL
#define WF_TABLE_OFF     0x0161ad28UL
#define WF_MAX_MODES     16U
#define MAX_KERNEL_OFF   0x10000000UL
#define MAX_TEXT_OFF     0x04000000UL
#define RO_REGION_LIMIT  0x01c00000UL
#define KADDR_MIN        0xffffff8000000000UL

extern int printk(const char *fmt, ...);
extern int scnprintf(char *buf, size_t size, const char *fmt, ...);

struct module;
struct kernel_param;

struct kernel_param_ops {
    u32 flags;
    int (*set)(const char *val, const struct kernel_param *kp);
    int (*get)(char *buffer, const struct kernel_param *kp);
    void (*free)(void *arg);
};

struct kernel_param {
    const char *name;
    struct module *mod;
    const struct kernel_param_ops *ops;
    const u16 perm;
    s8 level;
    u8 flags;
    void *arg;
};

extern struct module __this_module;

static u64 kbase;
static u64 g_ret;
static u64 g_off = 0xffffffffUL;
static volatile int g_lock;

static u8  wf_dirty[WF_MAX_MODES];
static u32 wf_orig[WF_MAX_MODES];

static inline int try_lock(void)
{
    return __atomic_exchange_n(&g_lock, 1, __ATOMIC_ACQUIRE) == 0;
}

static inline void unlock(void)
{
    __atomic_store_n(&g_lock, 0, __ATOMIC_RELEASE);
}

static inline void flush_icache_word(u64 addr)
{
    __asm__ volatile(
        "dc cvau, %0\n"
        "dsb ish\n"
        "ic ivau, %0\n"
        "dsb ish\n"
        "isb\n"
        :
        : "r"(addr)
        : "memory");
}

static int is_delim(char c)
{
    return c == ' ' || c == '\t' || c == ',' || c == '\n' || c == '\r' || c == '\0';
}

/*
 * Parse an unsigned 64-bit integer.
 * Supports "0x"/"0X" prefix for hex; otherwise uses default_base (10 or 16).
 * Returns 1 on success, 0 on missing/invalid/overflowing input.
 */
static int parse_u64(const char **sp, u64 *out, int default_base)
{
    const char *s = *sp;
    u64 v = 0;
    int base = default_base;
    int digits = 0;

    while (*s == ' ' || *s == '\t' || *s == ',')
        s++;

    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        base = 16;
        s += 2;
    }

    while (*s) {
        u64 d;
        char c = *s;
        if (c >= '0' && c <= '9')
            d = (u64)(c - '0');
        else if (base == 16 && c >= 'a' && c <= 'f')
            d = (u64)(c - 'a' + 10);
        else if (base == 16 && c >= 'A' && c <= 'F')
            d = (u64)(c - 'A' + 10);
        else
            break;

        if (base == 16) {
            if (v > (0xffffffffffffffffUL >> 4))
                return 0;
            v = (v << 4) | d;
        } else {
            if (v > (0xffffffffffffffffUL - d) / 10UL)
                return 0;
            v = v * 10UL + d;
        }
        digits++;
        s++;
    }

    if (digits == 0 || !is_delim(*s))
        return 0;

    *out = v;
    *sp = s;
    return 1;
}

static int parse_end(const char *s)
{
    while (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r')
        s++;
    return *s == '\0';
}

static int set_mem_rw_page(u64 addr)
{
    int (*fn)(unsigned long, int) = (int (*)(unsigned long, int))(kbase + SET_MEM_RW_OFF);
    return fn(addr & ~0xfffUL, 1);
}

static int set_mem_ro_page(u64 addr)
{
    int (*fn)(unsigned long, int) = (int (*)(unsigned long, int))(kbase + SET_MEM_RO_OFF);
    return fn(addr & ~0xfffUL, 1);
}

static int set_dget(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 addr;
    u32 v;
    (void)kp;

    if (!val || !parse_u64(&p, &addr, 16) || !parse_end(p))
        return -EINVAL;
    if (addr < KADDR_MIN || (addr & 3UL) != 0)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    v = *(volatile u32 *)addr;
    g_ret = (u64)v;
    unlock();

    printk(KERN_INFO "onyxepd: dget 0x%lx = 0x%lx\n", addr, (u64)v);
    return 0;
}

static int set_dset(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 addr, v64;
    u32 oldv, newv;
    (void)kp;

    if (!val || !parse_u64(&p, &addr, 16) || !parse_u64(&p, &v64, 16) || !parse_end(p))
        return -EINVAL;
    if (addr < KADDR_MIN || (addr & 3UL) != 0 || v64 > 0xffffffffUL)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    oldv = *(volatile u32 *)addr;
    g_ret = (u64)oldv;
    *(volatile u32 *)addr = (u32)v64;
    newv = *(volatile u32 *)addr;
    unlock();

    printk(KERN_INFO "onyxepd: dset 0x%lx: 0x%lx -> 0x%lx\n", addr, (u64)oldv, (u64)newv);
    return 0;
}

static int set_peek(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 off;
    u32 v;
    (void)kp;

    if (!kbase || !val || !parse_u64(&p, &off, 16) || !parse_end(p))
        return -EINVAL;
    if ((off & 3UL) != 0 || off >= MAX_KERNEL_OFF)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    v = *(volatile u32 *)(kbase + off);
    g_ret = (u64)v;
    unlock();

    printk(KERN_INFO "onyxepd: peek 0x%lx = 0x%lx\n", off, (u64)v);
    return 0;
}

static int set_peekq(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 off, v;
    (void)kp;

    if (!kbase || !val || !parse_u64(&p, &off, 16) || !parse_end(p))
        return -EINVAL;
    if ((off & 7UL) != 0 || off >= MAX_KERNEL_OFF)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    v = *(volatile u64 *)(kbase + off);
    g_ret = v;
    unlock();

    printk(KERN_INFO "onyxepd: peekq 0x%lx = 0x%lx\n", off, v);
    return 0;
}

static int set_poke(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 off, v64, addr;
    u32 oldv, newv;
    int ro_region;
    int rc;
    (void)kp;

    if (!kbase || !val || !parse_u64(&p, &off, 16) || !parse_u64(&p, &v64, 16) || !parse_end(p))
        return -EINVAL;
    if ((off & 3UL) != 0 || off >= MAX_KERNEL_OFF || v64 > 0xffffffffUL)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    addr = kbase + off;
    oldv = *(volatile u32 *)addr;
    g_ret = (u64)oldv;
    ro_region = (off < RO_REGION_LIMIT);

    if (ro_region) {
        rc = set_mem_rw_page(addr);
        if (rc != 0) {
            unlock();
            printk(KERN_ERR "onyxepd: poke set_memory_rw failed (%d) at 0x%lx\n", rc, off);
            return rc;
        }
    }

    *(volatile u32 *)addr = (u32)v64;
    if (ro_region) {
        flush_icache_word(addr);
        set_mem_ro_page(addr);
    }
    newv = *(volatile u32 *)addr;
    unlock();

    printk(KERN_INFO "onyxepd: poke 0x%lx 0x%lx -> 0x%lx (was 0x%lx)\n",
           off, v64, (u64)newv, (u64)oldv);
    return 0;
}

static int set_wf(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 mode, wf, addr;
    u32 oldv, newv;
    int rc;
    (void)kp;

    /* Default base 10 (matches ctl.sh get/wf), 0x prefix also accepted */
    if (!kbase || !val || !parse_u64(&p, &mode, 10) || !parse_u64(&p, &wf, 10) || !parse_end(p))
        return -EINVAL;
    if (mode >= WF_MAX_MODES || wf > 0xffffffffUL)
        return -EINVAL;
    if (!try_lock())
        return -EBUSY;

    addr = kbase + WF_TABLE_OFF + (mode << 2);
    oldv = *(volatile u32 *)addr;
    g_ret = (u64)oldv;

    if (!wf_dirty[mode]) {
        wf_orig[mode] = oldv;
        wf_dirty[mode] = 1;
    }

    rc = set_mem_rw_page(addr);
    if (rc != 0) {
        unlock();
        printk(KERN_ERR "onyxepd: wf set_memory_rw failed (%d)\n", rc);
        return rc;
    }

    *(volatile u32 *)addr = (u32)wf;
    set_mem_ro_page(addr);
    newv = *(volatile u32 *)addr;
    unlock();

    printk(KERN_INFO "onyxepd: wf mode %lu: waveform %lu -> %lu (was %lu)\n",
           mode, wf, (u64)newv, (u64)oldv);
    return 0;
}

static int set_call(const char *val, const struct kernel_param *kp)
{
    const char *p = val;
    u64 off = 0, a0 = 0, a1 = 0, a2 = 0, a3 = 0;
    u64 addr, ret;
    u64 (*fn)(u64, u64, u64, u64);
    (void)kp;

    if (!kbase || !val || !parse_u64(&p, &off, 16))
        return -EINVAL;
    if (off == 0 || (off & 3UL) != 0 || off >= MAX_TEXT_OFF)
        return -EINVAL;

    if (!parse_end(p)) {
        if (!parse_u64(&p, &a0, 16)) return -EINVAL;
        if (!parse_end(p)) {
            if (!parse_u64(&p, &a1, 16)) return -EINVAL;
            if (!parse_end(p)) {
                if (!parse_u64(&p, &a2, 16)) return -EINVAL;
                if (!parse_end(p)) {
                    if (!parse_u64(&p, &a3, 16) || !parse_end(p)) return -EINVAL;
                }
            }
        }
    }

    if (!try_lock())
        return -EBUSY;

    g_off = off;
    addr = kbase + off;
    fn = (u64 (*)(u64, u64, u64, u64))addr;
    ret = fn(a0, a1, a2, a3);
    g_ret = ret;
    unlock();

    printk(KERN_INFO "onyxepd: call off=0x%lx addr=0x%lx args=%lx,%lx,%lx,%lx ret=0x%lx (%lu)\n",
           off, addr, a0, a1, a2, a3, ret, ret);
    return 0;
}

static int get_ret(char *buf, const struct kernel_param *kp)
{
    u64 v = __atomic_load_n(&g_ret, __ATOMIC_RELAXED);
    (void)kp;
    return scnprintf(buf, 4096, "0x%lx %lu\n", v, v);
}

static int get_base(char *buf, const struct kernel_param *kp)
{
    (void)kp;
    return scnprintf(buf, 4096, "0x%lx\n", kbase);
}

static int get_last(char *buf, const struct kernel_param *kp)
{
    u64 v = __atomic_load_n(&g_off, __ATOMIC_RELAXED);
    (void)kp;
    return scnprintf(buf, 4096, "0x%lx\n", v);
}

static const struct kernel_param_ops dget_ops  = { .set = set_dget };
static const struct kernel_param_ops dset_ops  = { .set = set_dset };
static const struct kernel_param_ops peekq_ops = { .set = set_peekq };
static const struct kernel_param_ops call_ops  = { .set = set_call };
static const struct kernel_param_ops ret_ops   = { .get = get_ret };
static const struct kernel_param_ops base_ops  = { .get = get_base };
static const struct kernel_param_ops last_ops  = { .get = get_last };
static const struct kernel_param_ops peek_ops  = { .set = set_peek };
static const struct kernel_param_ops poke_ops  = { .set = set_poke };
static const struct kernel_param_ops wf_ops    = { .set = set_wf };

#define DEF_PARAM(pname, pops, pperm) \
    static const char __param_str_##pname[] = #pname; \
    static const struct kernel_param __param_##pname \
        __attribute__((used, section("__param"), aligned(8))) = { \
            .name  = __param_str_##pname, \
            .mod   = &__this_module, \
            .ops   = &(pops), \
            .perm  = (pperm), \
            .level = -1, \
            .flags = 0, \
            .arg   = (void *)0, \
        }

DEF_PARAM(dget,     dget_ops,  0200);
DEF_PARAM(dset,     dset_ops,  0200);
DEF_PARAM(peekq,    peekq_ops, 0200);
DEF_PARAM(call,     call_ops,  0200);
DEF_PARAM(ret,      ret_ops,   0400);
DEF_PARAM(base,     base_ops,  0400);
DEF_PARAM(last_off, last_ops,  0400);
DEF_PARAM(peek,     peek_ops,  0200);
DEF_PARAM(poke,     poke_ops,  0200);
DEF_PARAM(wf,       wf_ops,    0200);

int __attribute__((section(".init.text"))) init_module(void)
{
    u64 base = (u64)printk - KBASE_PRINTK_OFF;
    if ((base & 0xfffUL) != 0 || base < KADDR_MIN) {
        printk(KERN_ERR "onyxepd: invalid kbase=0x%lx (printk=0x%lx), refusing to load\n",
               base, (u64)printk);
        return -EINVAL;
    }
    kbase = base;
    printk(KERN_INFO "onyxepd: loaded, kbase=0x%lx printk=0x%lx\n", kbase, (u64)printk);
    return 0;
}

void __attribute__((section(".exit.text"))) cleanup_module(void)
{
    u32 i;
    if (kbase && try_lock()) {
        for (i = 0; i < WF_MAX_MODES; i++) {
            if (wf_dirty[i]) {
                u64 addr = kbase + WF_TABLE_OFF + ((u64)i << 2);
                if (set_mem_rw_page(addr) == 0) {
                    *(volatile u32 *)addr = wf_orig[i];
                    set_mem_ro_page(addr);
                    wf_dirty[i] = 0;
                }
            }
        }
        unlock();
    }
    printk(KERN_INFO "onyxepd: unloaded\n");
}

static const char __modinfo_license[] __attribute__((used, section(".modinfo"))) =
    "license=GPL";
static const char __modinfo_desc[] __attribute__((used, section(".modinfo"))) =
    "description=Onyx EPD driver internals access";
