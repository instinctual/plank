# AVP relay handoff

Development, builds and internal headset deliveries are maintained in
[PLANK](../../README.md). The [root handoff](../../HANDOFF.md) records current
qualification. [Setup](setup/) owns the headset setup UI. [Drawing](drawing/)
owns the tablet protocol and Linux drawing service. Both services use the
[shared handoff fixtures](tests/fixtures/plank-drawing-handoff-v1/).

The [standalone handoff at import](https://github.com/instinctual/plank-avp-relay/blob/6ae1fb11544e71c4f586e683f94e97609d8c2aef/HANDOFF.md)
records the previous Linux 0.6.8 release and Setup build 41. The original Git
history and [attribution](ORIGINS.md) are preserved here.

On paired hardware, upgrade without resetting either service identity.
Verify Setup sees the existing enrollment, pen and pressure work through
Bluetooth and the network, and drawing recovers after reconnecting the tablet.
