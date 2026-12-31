# Builds $(OUT)/eboot.bin, a folder that ps4-shot can run without a package.
OUT := build
T   := $(OO_PS4_TOOLCHAIN)

$(OUT)/eboot.bin: main.c
	@mkdir -p $(OUT)
	clang --target=x86_64-pc-freebsd12-elf -fPIC -funwind-tables -O1 -g -Wall -Wextra \
	    -isysroot $(T) -isystem $(T)/include -c -o $(OUT)/main.o $<
	ld.lld $(OUT)/main.o -o $(OUT)/crash.elf -m elf_x86_64 -pie --script $(T)/link.x --eh-frame-hdr \
	    -L$(T)/lib -lc -lkernel -lScePad -lSceUserService $(T)/lib/crt1.o
	create-fself -in=$(OUT)/crash.elf -out=$(OUT)/crash.oelf --eboot $@ --paid 0x3800000000000011
