#
# Netbooted Debian root filesystems of the IoT-LAB nodes (README.md)
#
# Images (targets of the Dockerfile):
#   iot-lab-linux-base         (base)
#   iot-lab-open-linux-base    (open-linux-base)
#   iot-lab-open-linux-iotlab  (open-linux-iotlab)
#
# Jetson Nano images (targets of jetson-nano/Dockerfile, linux/arm64 only):
#   iot-lab-linux-base-jetson-nano   (jetson-nano-base)
#   iot-lab-open-linux-jetson-nano   (jetson-nano-open-linux)
#
# Jetson Orin images (targets of jetson-orin/Dockerfile, linux/arm64 only):
#   iot-lab-linux-base-jetson-orin   (jetson-orin-base)
#   iot-lab-open-linux-jetson-orin   (jetson-orin-open-linux)
#

IMAGE_PREFIX ?= fitiotlab/iot-lab
TAG ?= $(shell git describe --tags --always --dirty)
PLATFORMS ?= linux/arm/v7,linux/arm64
# iot-lab-yocto checkout with the A8 kernels built (make TARGET=a8
# build-kernel build-kernel-mtd-rw): the A8 kernel and the A8 kernel with
# writable NAND partitions. Needed by the armhf images only.
IOTLAB_YOCTO_DIR ?=
A8_KERNEL_DIR = $(IOTLAB_YOCTO_DIR)/build-a8/tmp/deploy/images/var-som-am35
A8_KERNEL_MTD_RW_DIR = $(IOTLAB_YOCTO_DIR)/build-a8/tmp/deploy/images/var-som-am35-mtd-rw
# buildx builder of the multi-platform builds: the docker driver of the
# default builder can't build or push multi-platform images
BUILDER ?= iot-lab-multiarch

TARGETS = base open-linux-base open-linux-iotlab
# image name of a target
image = $(IMAGE_PREFIX)-$(if $(filter base,$(1)),linux-base,$(1))

BUILD = docker buildx build --build-arg BASE_VERSION=$(TAG) \
	$(if $(IOTLAB_YOCTO_DIR),--build-context a8-kernel=$(A8_KERNEL_DIR) \
		--build-context a8-kernel-mtd-rw=$(A8_KERNEL_MTD_RW_DIR))

# Both A8 kernels are required when IOTLAB_YOCTO_DIR is set
ifneq ($(IOTLAB_YOCTO_DIR),)
  ifeq ($(wildcard $(A8_KERNEL_DIR)/uImage),)
    $(error $(A8_KERNEL_DIR)/uImage not found: iot-lab-yocto make TARGET=a8 build-kernel)
  endif
  ifeq ($(wildcard $(A8_KERNEL_MTD_RW_DIR)/uImage),)
    $(error $(A8_KERNEL_MTD_RW_DIR)/uImage not found: iot-lab-yocto make TARGET=a8 build-kernel-mtd-rw)
  endif
endif

.PHONY: builder $(foreach t,$(TARGETS),$(t)-armhf $(t)-arm64 push-$(t))

# <target>-armhf, <target>-arm64: build one platform and load the image in
# the local Docker daemon
$(addsuffix -armhf,$(TARGETS)): %-armhf:
	$(BUILD) --target $* --platform linux/arm/v7 -t $(call image,$*):$(TAG) --load .

$(addsuffix -arm64,$(TARGETS)): %-arm64:
	$(BUILD) --target $* --platform linux/arm64 -t $(call image,$*):$(TAG) --load .

# Create the multi-platform builder (docker-container driver) if missing
builder:
	docker buildx inspect $(BUILDER) > /dev/null 2>&1 || \
		docker buildx create --name $(BUILDER) --driver docker-container

# push-<target>: build all platforms and push the multi-platform image
$(addprefix push-,$(TARGETS)): push-%: builder
	$(BUILD) --builder $(BUILDER) --target $* --platform $(PLATFORMS) \
		-t $(call image,$*):$(TAG) --push .

# Jetson Nano images: Ubuntu 18.04 (Jetson Linux R32), linux/arm64 only
JETSON_TARGETS = jetson-nano-base jetson-nano-open-linux
jetson_image = $(IMAGE_PREFIX)-$(if $(filter jetson-nano-base,$(1)),linux-base-jetson-nano,open-linux-jetson-nano)
JETSON_BUILD = docker buildx build -f jetson-nano/Dockerfile --build-arg BASE_VERSION=$(TAG) \
	--platform linux/arm64

.PHONY: $(JETSON_TARGETS) $(addprefix push-,$(JETSON_TARGETS))

# jetson-nano-base, jetson-nano-open-linux: build and load the image in the
# local Docker daemon
$(JETSON_TARGETS):
	$(JETSON_BUILD) --target $@ -t $(call jetson_image,$@):$(TAG) --load .

$(addprefix push-,$(JETSON_TARGETS)): push-%: builder
	$(JETSON_BUILD) --builder $(BUILDER) --target $* -t $(call jetson_image,$*):$(TAG) --push .

# Jetson Orin images: Ubuntu 22.04 (Jetson Linux R36), linux/arm64 only
ORIN_TARGETS = jetson-orin-base jetson-orin-open-linux
orin_image = $(IMAGE_PREFIX)-$(if $(filter jetson-orin-base,$(1)),linux-base-jetson-orin,open-linux-jetson-orin)
ORIN_BUILD = docker buildx build -f jetson-orin/Dockerfile --build-arg BASE_VERSION=$(TAG) \
	--platform linux/arm64

.PHONY: $(ORIN_TARGETS) $(addprefix push-,$(ORIN_TARGETS))

# jetson-orin-base, jetson-orin-open-linux: build and load the image in the
# local Docker daemon
$(ORIN_TARGETS):
	$(ORIN_BUILD) --target $@ -t $(call orin_image,$@):$(TAG) --load .

$(addprefix push-,$(ORIN_TARGETS)): push-%: builder
	$(ORIN_BUILD) --builder $(BUILDER) --target $* -t $(call orin_image,$*):$(TAG) --push .
