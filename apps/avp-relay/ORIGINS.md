# AVP relay source history

Management, the Linux package, firmware notices and the headset Setup app come
from [PLANK AVP Relay](https://github.com/instinctual/plank-avp-relay/commit/6ae1fb11544e71c4f586e683f94e97609d8c2aef).
Release 0.6.8 and Setup build 41 are the migration baselines. Historical
deployment examples were generalized for the public PLANK repository.

The [drawing source](https://github.com/cnoellert/plank-tablet-relay/commit/029721f9b60833d36aa31f4da558cf8325e111ca)
is the revision shipped in the 0.6.8 installer. Its upstream Git archive SHA-256
is `fcc72945f4d3a2efc8d3dc55f6702aa131c08223a587219aba4fc6a2df542652`.
The original authors, GPL notices, firmware licenses, and vendored worker
attribution remain with the code. New changes to all components belong here.

Both relay services compile the common pairing and TCP helpers in
[`shared/pairing`](shared/pairing/). Each service supplies its own wire protocol,
identity store and enrollment policy. The native Apple clients and Relay Setup
compile the same [registration request and receipt](shared/registration/).
