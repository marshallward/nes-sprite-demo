AS = ca65
LD = ld65

BUILD = build
SRC = src
INC = inc
CFG = cfg

CONFIG = $(CFG)/nrom128.cfg
PRG = $(BUILD)/prg.bin
CHR = $(BUILD)/chr.bin
NES = $(BUILD)/jump.nes

# TODO: Automate?
OBJECTS = $(BUILD)/main.o $(BUILD)/pad.o $(BUILD)/bg.o $(BUILD)/move.o \
	$(BUILD)/platform.o $(BUILD)/dash.o $(BUILD)/header.o


# Build rules

all: $(NES)

doc: FORCE
	make -C doc/

# Append the CHR ROM
$(NES): $(PRG) $(CHR)
	cat $(PRG) > $@
	cat $(CHR) >> $@

# Build the PRG ROM
$(PRG): $(OBJECTS) | $(BUILD) $(CONFIG)
	$(LD) --dbgfile $(BUILD)/jump.dbg -C $(CONFIG) -o $@ $^

# Preserve the original six tiles, append ramps and player, then zero-pad.
PLAYER_ART = tools/player.py assets/player.txt assets/run.txt assets/jump.txt assets/dash.txt assets/streak.txt
$(CHR): assets/ball.bin tools/gen_chr.py $(PLAYER_ART) | $(BUILD)
	python3 tools/gen_chr.py assets/ball.bin $@

$(BUILD)/player_frame.inc: $(PLAYER_ART) | $(BUILD)
	python3 tools/player.py > $@.tmp
	mv $@.tmp $@

.PHONY: preview
preview: | $(BUILD)
	python3 tools/player.py $(BUILD)/player.png
	python3 tools/player.py $(BUILD)/idle.gif
	python3 tools/player.py --run $(BUILD)/run.gif
	python3 tools/player.py --jump $(BUILD)/jump.png
	python3 tools/player.py --dash $(BUILD)/dash.png
	python3 tools/player.py --dash-motion $(BUILD)/dash.gif

# Compile the main program
$(BUILD)/main.o: $(INC)/ppu.inc $(INC)/apu.inc $(INC)/boot.inc $(BUILD)/player_frame.inc
$(BUILD)/bg.o: $(INC)/ppu.inc

$(BUILD)/%.o: $(SRC)/%.s | $(BUILD)
	$(AS) -g -t none -I inc -I $(BUILD) -o $@ $<

$(BUILD):
	mkdir -p $(BUILD)

# Submake force rule
FORCE:

# Wipe the build
clean:
	rm -rf $(BUILD)
