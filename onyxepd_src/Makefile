CC := /usr/bin/clang
LD := /opt/homebrew/bin/ld.lld
CFLAGS := --target=aarch64-linux-gnu -O2 -ffreestanding -fno-pic -fno-pie \
          -fno-stack-protector -fno-common -mcmodel=large -mgeneral-regs-only \
          -nostdlib -nostdinc -Wall -Wextra

all: onyx_epd_api.ko

onyx_epd_api.o: onyx_epd_api.c
	$(CC) $(CFLAGS) -c -o $@ $<

glue.o: glue.c
	$(CC) $(CFLAGS) -c -o $@ $<

onyx_epd_api.ko: onyx_epd_api.o glue.o module.lds
	$(LD) -r -T module.lds -o $@ onyx_epd_api.o glue.o

clean:
	rm -f onyx_epd_api.o glue.o onyx_epd_api.ko
