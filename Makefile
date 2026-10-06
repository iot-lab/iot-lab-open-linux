#
# Netbooted Debian root filesystems of the IoT-LAB nodes (README.md)
#
# Images (targets of the Dockerfile):
#   iot-lab-linux-base         (base)
#   iot-lab-open-linux-base    (open-linux-base)
#   iot-lab-open-linux-iotlab  (open-linux-iotlab)
#

IMAGE_PREFIX ?= fitiotlab/iot-lab
TAG ?= $(shell git describe --tags --always --dirty)
PLATFORMS ?= linux/arm/v7,linux/arm64
# Deploy directories of the iot-lab-yocto a8 target (A8 kernels)
A8_KERNEL_DIR ?=
A8_KERNEL_MTD_RW_DIR ?=
# buildx builder of the multi-platform builds: the docker driver of the
# default builder can't build or push multi-platform images
BUILDER ?= iot-lab-multiarch

TARGETS = base open-linux-base open-linux-iotlab
# image name of a target
image = $(IMAGE_PREFIX)-$(if $(filter base,$(1)),linux-base,$(1))

BUILD = docker buildx build --build-arg BASE_VERSION=$(TAG) \
	$(if $(A8_KERNEL_DIR),--build-context a8-kernel=$(A8_KERNEL_DIR)) \
	$(if $(A8_KERNEL_MTD_RW_DIR),--build-context a8-kernel-mtd-rw=$(A8_KERNEL_MTD_RW_DIR))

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
