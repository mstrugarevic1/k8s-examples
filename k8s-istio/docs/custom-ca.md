# Custom CA

By default, istiod creates its own self-signed root CA. This lab gives istiod an intermediate CA instead, signed by a root that you control.

## The Chain

| Certificate | Signed by | Lifetime | Where the key is |
| --- | --- | --- | --- |
| Root CA | itself | 3650 days | `certs/` on your disk, never in the cluster |
| Intermediate CA | root CA | 365 days | `certs/` and the `cacerts` secret |
| Workload | intermediate CA | 1 hour | only in the memory of the proxy |

`make certs` creates the root and the intermediate with `openssl`. It stores them in the secret `cacerts` in `istio-system`. This must happen before the Istio install, because istiod reads the secret when it starts. Without it, istiod creates a self-signed root.

The proxy creates its own key and sends a signing request to istiod. Istiod checks the ServiceAccount token and signs the certificate.

The default workload lifetime is 24 hours. The lab sets `SECRET_TTL=1h`, so you can see a renewal. The proxy renews at about half of the lifetime, here after about 30 minutes.

## Read a Certificate

```bash
make show-cert APP=orders
```

```text
Issuer: O=Istio, CN=Istio Intermediate CA 1
Not Before: Dec 25 15:38:15 2026 GMT
Not After : Dec 25 16:40:15 2026 GMT
URI:spiffe://cluster.local/ns/shop/sa/orders
```

The URI is the identity that the authorization policies check. `Not Before` is 2 minutes in the past, to allow for clock differences.

## Rotate the Intermediate CA

```bash
make rotate-ca
```

1. The script creates `Istio Intermediate CA 2`, signed by the same root, and updates the secret.
2. The kubelet updates the mounted files. This can take a minute or more.
3. Istiod sees the change and loads the new CA. It does not restart.
4. The script restarts `orders`, so it gets a new certificate at once.
5. The script shows the issuers of `orders` and `payments`, and runs the tests.

`payments` still has a certificate from the old intermediate, unless its proxy has renewed since then. Both work together: every workload trusts the root, and each proxy sends its intermediate together with its own certificate. The other workloads move to the new intermediate when their proxies renew.

The old intermediate stays valid until it expires. If its key is stolen, this rotation is not enough.

## Root Rotation

This lab does not rotate the root. By default, istiod does not accept a changed root at runtime. It logs a warning and keeps the old CA.

Replacing a root needs a period in which all workloads trust both the old and the new root. Only then can the new root start to sign, and the old one can be removed after no certificate uses it.

## Other CAs

In a real setup, HashiCorp Vault or AWS Private CA can sign the intermediate instead of `openssl`, so the root key never touches a local disk. AWS Secrets Manager is not a CA. It only stores secrets: it can hold the intermediate key, but it cannot sign a certificate.
