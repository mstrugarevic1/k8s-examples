# Runbooks

| Alert | Source | Runbook |
| --- | --- | --- |
| `FluentBitDroppingRecords` | repository | [FluentBitDroppingRecords](FluentBitDroppingRecords.md) |
| `FluentBitOutputRetriesSustained` | repository | [FluentBitOutputRetriesSustained](FluentBitOutputRetriesSustained.md) |
| `LokiDiscardingRecords` | repository | [LokiDiscardingRecords](LokiDiscardingRecords.md) |
| `LokiIngestionFailures` | repository | [LokiIngestionFailures](LokiIngestionFailures.md) |
| `GoldenPathPersistentVolumeAlmostFull` | repository | [GoldenPathPersistentVolumeAlmostFull](GoldenPathPersistentVolumeAlmostFull.md) |
| `KubeNodeNotReady` | default rules | [NodeNotReady](NodeNotReady.md) |
| `KubePodCrashLooping` | default rules | [PodCrashLooping](PodCrashLooping.md) |
| `KubePodNotReady` | default rules | [PodStuckPending](PodStuckPending.md) |
| `TargetDown` | default rules | [TargetDown](TargetDown.md) |
| `KubeDeploymentReplicasMismatch`, `KubeDeploymentRolloutStuck`, `KubeStatefulSetReplicasMismatch` | default rules | [WorkloadUnavailable](WorkloadUnavailable.md) |
| None | manual use | [ContainerOOMKilled](ContainerOOMKilled.md) |

No installed alert matches `ContainerOOMKilled`. Use that runbook when a dashboard shows an OOM kill.
