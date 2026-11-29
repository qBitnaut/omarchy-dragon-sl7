# SPDX-License-Identifier: GPL-2.0-only
# Out-of-tree build of the omarchy-sl7-camera modules (vd55g and ov02c10).
# DKMS runs it as: make -C <kernel build dir> M=<this dir> modules, which reads the
# first branch (KERNELRELEASE is set). @VERSION@ becomes the package version.
ifneq ($(KERNELRELEASE),)
obj-m := vd55g.o ov02c10.o
ccflags-y := -DOMARCHY_SL7_CAMERA_VERSION=\"@VERSION@\"
else
KDIR ?= /lib/modules/$(shell uname -r)/build

all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
endif
