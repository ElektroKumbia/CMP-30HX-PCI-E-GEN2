obj-m += phy_gen2_injector.o

KDIR := /lib/modules/$(shell uname -r)/build
PWD := $(shell pwd)

ccflags-y += -I$(src)/include

all:
	make -C $(KDIR) M=$(PWD) modules

clean:
	make -C $(KDIR) M=$(PWD) clean

# Userspace unit tests for the pure logic in include/phy_gen2_registers.h
# (no kernel, no GPU required)
test:
	$(CC) -std=gnu11 -Wall -Wextra -Werror -O2 -Iinclude \
		tests/unit/test_logic.c -o /tmp/phy_gen2_test
	/tmp/phy_gen2_test

.PHONY: all clean test
