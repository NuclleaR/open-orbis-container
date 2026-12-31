# Builds build/hello-ps4.pkg. Run it in the container: bin/ps4 make -C examples/hello-ps4
# build/app is what goes into the package, and ps4-shot runs that folder as well.
ifndef OO_PS4_TOOLCHAIN
$(error OO_PS4_TOOLCHAIN is not set: run this inside the ps4-dev container)
endif

NAME       := hello-ps4
TITLE      := Hello PS4
VERSION    := 1.00
TITLE_ID   := HELO00001
# Exactly 36 characters: the part after the last "-" has 16.
CONTENT_ID := IV0000-$(TITLE_ID)_00-HELLOPS400000000
LIBS       := -lc -lkernel -lc++ -lScePad -lSceSystemService -lSceUserService -lSceVideoOut

BUILD   := build
APP     := $(BUILD)/app
SOURCES := $(wildcard source/*.cpp)
OBJECTS := $(SOURCES:source/%.cpp=$(BUILD)/%.o)
# The icon and the modules every package needs come with the toolchain.
SAMPLE       := $(OO_PS4_TOOLCHAIN)/samples/hello_world
SAMPLE_FILES := sce_sys/icon0.png sce_sys/about/right.sprx sce_module/libc.prx sce_module/libSceFios2.prx
FILES        := eboot.bin sce_sys/param.sfo $(SAMPLE_FILES) assets/font.ttf

# gnu++ and not c++: the toolchain's libc++ uses POSIX functions that the strict mode hides.
CXXFLAGS := --target=x86_64-pc-freebsd12-elf -fPIC -funwind-tables -std=gnu++20 -O2 -g -Wall -Wextra \
            -isysroot $(OO_PS4_TOOLCHAIN) -isystem $(OO_PS4_TOOLCHAIN)/include/c++/v1 -isystem $(OO_PS4_TOOLCHAIN)/include
LDFLAGS  := -m elf_x86_64 -pie --script $(OO_PS4_TOOLCHAIN)/link.x --eh-frame-hdr -L$(OO_PS4_TOOLCHAIN)/lib

.DELETE_ON_ERROR:
.PHONY: all clean

all: $(BUILD)/$(NAME).pkg

$(BUILD)/$(NAME).pkg: $(FILES:%=$(APP)/%)
	cd $(APP) && create-gp4 -out $(NAME).gp4 --content-id=$(CONTENT_ID) --files "$(FILES)" \
	  && PkgTool.Core pkg_build $(NAME).gp4 .. && rm $(NAME).gp4
	mv $(BUILD)/$(CONTENT_ID).pkg $@

# $(BUILD)/$(NAME).elf keeps the debug lines, for llvm-addr2line.
$(APP)/eboot.bin: $(OBJECTS)
	@mkdir -p $(@D)
	ld.lld $^ -o $(BUILD)/$(NAME).elf $(LDFLAGS) $(LIBS) $(OO_PS4_TOOLCHAIN)/lib/crt1.o
	create-fself -in=$(BUILD)/$(NAME).elf -out=$(BUILD)/$(NAME).oelf --eboot $@ --paid 0x3800000000000011

$(BUILD)/%.o: source/%.cpp
	@mkdir -p $(@D)
	clang++ $(CXXFLAGS) -MMD -c -o $@ $<

$(APP)/sce_sys/param.sfo: Makefile
	@mkdir -p $(@D)
	PkgTool.Core sfo_new $@
	PkgTool.Core sfo_setentry $@ APP_TYPE --type Integer --maxsize 4 --value 1
	PkgTool.Core sfo_setentry $@ APP_VER --type Utf8 --maxsize 8 --value '$(VERSION)'
	PkgTool.Core sfo_setentry $@ ATTRIBUTE --type Integer --maxsize 4 --value 0
	PkgTool.Core sfo_setentry $@ CATEGORY --type Utf8 --maxsize 4 --value 'gd'
	PkgTool.Core sfo_setentry $@ CONTENT_ID --type Utf8 --maxsize 48 --value '$(CONTENT_ID)'
	PkgTool.Core sfo_setentry $@ DOWNLOAD_DATA_SIZE --type Integer --maxsize 4 --value 0
	PkgTool.Core sfo_setentry $@ SYSTEM_VER --type Integer --maxsize 4 --value 0
	PkgTool.Core sfo_setentry $@ TITLE --type Utf8 --maxsize 128 --value '$(TITLE)'
	PkgTool.Core sfo_setentry $@ TITLE_ID --type Utf8 --maxsize 12 --value '$(TITLE_ID)'
	PkgTool.Core sfo_setentry $@ VERSION --type Utf8 --maxsize 8 --value '$(VERSION)'

$(SAMPLE_FILES:%=$(APP)/%): $(APP)/%: $(SAMPLE)/%
	@mkdir -p $(@D)
	cp $< $@

# The app brings its own font: the console's fonts are Sony's files, which the emulator does not have.
$(APP)/assets/font.ttf: /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf
	@mkdir -p $(@D)
	cp $< $@

clean:
	rm -rf $(BUILD)

-include $(OBJECTS:.o=.d)
