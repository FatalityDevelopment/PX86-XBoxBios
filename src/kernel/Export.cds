/*******************************************************************************
 Kernel - what programs can call. They know it by number only.
 ******************************************************************************/

processor x86


//==============================================================================
// Values, and functions that only stop a debugger
//==============================================================================

memalign quad

TimeIncrement:
    .word 10000                             // 100 ns that the clock goes on with each interrupt

KernelVersion:
    .half 1, 0, 5838, 1

HalDiskCachePartitionCount:
    .word 3                                 // X, Y and Z

KdDebuggerEnabled:
    .byte 0

KdDebuggerNotPresent:
    .byte 1, 0, 0


//------------------------------------------------------------------------------
DbgBreakPointWithStatus:                    // Status
    int3
    ret 4


//------------------------------------------------------------------------------
DbgBreakPoint:
    int3
    ret


//==============================================================================
// Functions that are missing: an address for each number, with int3 at it
//==============================================================================

define MissingCount         379

Missing:
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc
    .byte $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc, $cc


//==============================================================================
// Exports: the address of each, from number 1 on. Missing-$80010000+number is
// written as one number.
//==============================================================================

memalign quad

Exports:
    .word 0, 0, 0
    .word :Exports.name-$80010000, 1
    .word 378, 0
    .word :Exports.table-$80010000, 0, 0

Exports.name:
    .byte $78, $62, $6f, $78, $6b, $72, $6e, $6c, $2e, $65, $78, $65, 0, 0, 0, 0    // xboxkrnl.exe

Exports.table:
    .word :AvGetSavedDataAddress-$80010000                // 1 AvGetSavedDataAddress
    .word :AvSendTVEncoderOption-$80010000                // 2 AvSendTVEncoderOption
    .word :AvSetDisplayMode-$80010000                     // 3 AvSetDisplayMode
    .word :AvSetSavedDataAddress-$80010000                // 4 AvSetSavedDataAddress
    .word :DbgBreakPoint-$80010000                            // 5
    .word :DbgBreakPointWithStatus-$80010000                  // 6
    .word :DbgLoadImageSymbols-$80010000                    // 7 DbgLoadImageSymbols
    .word :DbgPrint-$80010000                             // 8 DbgPrint
    .word :HalReadSMCTrayState-$80010000                  // 9 HalReadSMCTrayState
    .word :DbgPrompt-$80010000                             // 10 DbgPrompt
    .word :DbgUnLoadImageSymbols-$80010000                 // 11 DbgUnLoadImageSymbols
    .word :ExAcquireReadWriteLockExclusive-$80010000          // 12
    .word :ExAcquireReadWriteLockShared-$80010000             // 13
    .word :ExAllocatePool-$80010000                           // 14
    .word :ExAllocatePoolWithTag-$80010000                    // 15
    .word :ExEventObjectType-$80010000                        // 16
    .word :ExFreePool-$80010000                               // 17
    .word :ExInitializeReadWriteLock-$80010000                // 18
    .word :ExInterlockedAddLargeInteger-$80010000             // 19
    .word :ExInterlockedAddLargeStatistic-$80010000           // 20
    .word :ExInterlockedCompareExchange64-$80010000           // 21
    .word :ExMutantObjectType-$80010000                       // 22
    .word :ExQueryPoolBlockSize-$80010000                     // 23
    .word :ExQueryNonVolatileSetting-$80010000            // 24 ExQueryNonVolatileSetting
    .word :ExReadWriteRefurbInfo-$80010000                // 25 ExReadWriteRefurbInfo
    .word :ExRaiseException-$80010000                     // 26 ExRaiseException
    .word :ExRaiseStatus-$80010000                            // 27
    .word :ExReleaseReadWriteLock-$80010000                   // 28
    .word :ExSaveNonVolatileSetting-$80010000             // 29 ExSaveNonVolatileSetting
    .word :ExSemaphoreObjectType-$80010000                    // 30
    .word :ExTimerObjectType-$80010000                        // 31
    .word :ExfInterlockedInsertHeadList-$80010000             // 32
    .word :ExfInterlockedInsertTailList-$80010000             // 33
    .word :ExfInterlockedRemoveHeadList-$80010000             // 34
    .word :FscGetCacheSize-$80010000                      // 35 FscGetCacheSize
    .word :FscInvalidateIdleBlocks-$80010000               // 36 FscInvalidateIdleBlocks
    .word :FscSetCacheSize-$80010000                      // 37 FscSetCacheSize
    .word :HalClearSoftwareInterrupt-$80010000                // 38
    .word :HalDisableSystemInterrupt-$80010000                // 39
    .word :HalDiskCachePartitionCount-$80010000           // 40 HalDiskCachePartitionCount
    .word :K.DiskModel-$80010000                          // 41 HalDiskModelNumber
    .word :K.DiskSerial-$80010000                         // 42 HalDiskSerialNumber
    .word :HalEnableSystemInterrupt-$80010000                 // 43
    .word :HalGetInterruptVector-$80010000                    // 44
    .word :HalReadSMBusValue-$80010000                    // 45 HalReadSMBusValue
    .word :HalReadWritePCISpace-$80010000                  // 46 HalReadWritePCISpace
    .word :HalRegisterShutdownNotification-$80010000      // 47 HalRegisterShutdownNotification
    .word :HalRequestSoftwareInterrupt-$80010000              // 48
    .word :HalReturnToFirmware-$80010000                      // 49 HalReturnToFirmware
    .word :HalWriteSMBusValue-$80010000                   // 50 HalWriteSMBusValue
    .word :InterlockedCompareExchange-$80010000               // 51
    .word :InterlockedDecrement-$80010000                     // 52
    .word :InterlockedIncrement-$80010000                     // 53
    .word :InterlockedExchange-$80010000                      // 54
    .word :InterlockedExchangeAdd-$80010000                   // 55
    .word :InterlockedFlushSList-$80010000                    // 56
    .word :InterlockedPopEntrySList-$80010000                 // 57
    .word :InterlockedPushEntrySList-$80010000                // 58
    .word :IoAllocateIrp-$80010000                         // 59 IoAllocateIrp
    .word :IoBuildAsynchronousFsdRequest-$80010000         // 60 IoBuildAsynchronousFsdRequest
    .word :IoBuildDeviceIoControlRequest-$80010000         // 61 IoBuildDeviceIoControlRequest
    .word :IoBuildSynchronousFsdRequest-$80010000          // 62 IoBuildSynchronousFsdRequest
    .word :IoCheckShareAccess-$80010000                    // 63 IoCheckShareAccess
    .word :IoCompletionObjectType-$80010000                // 64 IoCompletionObjectType
    .word :IoCreateDevice-$80010000                       // 65 IoCreateDevice
    .word :IoCreateFile-$80010000                          // 66 IoCreateFile
    .word :IoCreateSymbolicLink-$80010000                     // 67 IoCreateSymbolicLink
    .word :IoDeleteDevice-$80010000                        // 68 IoDeleteDevice
    .word :IoDeleteSymbolicLink-$80010000                     // 69 IoDeleteSymbolicLink
    .word :IoDeviceObjectType-$80010000                    // 70 IoDeviceObjectType
    .word :IoFileObjectType-$80010000                         // 71 IoFileObjectType
    .word :IoFreeIrp-$80010000                             // 72 IoFreeIrp
    .word :IoInitializeIrp-$80010000                       // 73 IoInitializeIrp
    .word :IoInvalidDeviceRequest-$80010000                // 74 IoInvalidDeviceRequest
    .word :IoQueryFileInformation-$80010000                // 75 IoQueryFileInformation
    .word :IoQueryVolumeInformation-$80010000              // 76 IoQueryVolumeInformation
    .word :IoQueueThreadIrp-$80010000                      // 77 IoQueueThreadIrp
    .word :IoRemoveShareAccess-$80010000                   // 78 IoRemoveShareAccess
    .word :IoSetIoCompletion-$80010000                     // 79 IoSetIoCompletion
    .word :IoSetShareAccess-$80010000                      // 80 IoSetShareAccess
    .word :IoStartNextPacket-$80010000                     // 81 IoStartNextPacket
    .word :IoStartNextPacketByKey-$80010000                // 82 IoStartNextPacketByKey
    .word :IoStartPacket-$80010000                         // 83 IoStartPacket
    .word :IoSynchronousDeviceIoControlRequest-$80010000   // 84 IoSynchronousDeviceIoControlRequest
    .word :IoSynchronousFsdRequest-$80010000               // 85 IoSynchronousFsdRequest
    .word :IofCallDriver-$80010000                         // 86 IofCallDriver
    .word :IofCompleteRequest-$80010000                    // 87 IofCompleteRequest
    .word :KdDebuggerEnabled-$80010000                        // 88
    .word :KdDebuggerNotPresent-$80010000                     // 89
    .word :IoDismountVolume-$80010000                      // 90 IoDismountVolume
    .word :IoDismountVolumeByName-$80010000               // 91 IoDismountVolumeByName
    .word :KeAlertResumeThread-$80010000                      // 92
    .word :KeAlertThread-$80010000                            // 93
    .word :KeBoostPriorityThread-$80010000                    // 94
    .word :KeBugCheck-$80010000                               // 95
    .word :KeBugCheckEx-$80010000                             // 96
    .word :KeCancelTimer-$80010000                            // 97
    .word :KeConnectInterrupt-$80010000                       // 98
    .word :KeDelayExecutionThread-$80010000                   // 99
    .word :KeDisconnectInterrupt-$80010000                    // 100
    .word :KeEnterCriticalRegion-$80010000                    // 101
    .word :MmGlobalData-$80010000                         // 102 MmGlobalData
    .word :KeGetCurrentIrql-$80010000                         // 103
    .word :KeGetCurrentThread-$80010000                       // 104
    .word :KeInitializeApc-$80010000                          // 105
    .word :KeInitializeDeviceQueue-$80010000              // 106 KeInitializeDeviceQueue
    .word :KeInitializeDpc-$80010000                          // 107
    .word :KeInitializeEvent-$80010000                        // 108
    .word :KeInitializeInterrupt-$80010000                    // 109
    .word :KeInitializeMutant-$80010000                       // 110
    .word :KeInitializeQueue-$80010000                    // 111 KeInitializeQueue
    .word :KeInitializeSemaphore-$80010000                    // 112
    .word :KeInitializeTimerEx-$80010000                      // 113
    .word :KeInsertByKeyDeviceQueue-$80010000             // 114 KeInsertByKeyDeviceQueue
    .word :KeInsertDeviceQueue-$80010000                  // 115 KeInsertDeviceQueue
    .word :KeInsertHeadQueue-$80010000                    // 116 KeInsertHeadQueue
    .word :KeInsertQueue-$80010000                        // 117 KeInsertQueue
    .word :KeInsertQueueApc-$80010000                         // 118
    .word :KeInsertQueueDpc-$80010000                         // 119
    .word :K.InterruptTime-$80010000                          // 120 KeInterruptTime
    .word :KeIsExecutingDpc-$80010000                         // 121
    .word :KeLeaveCriticalRegion-$80010000                    // 122
    .word :KePulseEvent-$80010000                             // 123
    .word :KeQueryBasePriorityThread-$80010000                // 124
    .word :KeQueryInterruptTime-$80010000                     // 125
    .word :KeQueryPerformanceCounter-$80010000                // 126
    .word :KeQueryPerformanceFrequency-$80010000              // 127
    .word :KeQuerySystemTime-$80010000                        // 128
    .word :KeRaiseIrqlToDpcLevel-$80010000                    // 129
    .word :KeRaiseIrqlToSynchLevel-$80010000                  // 130
    .word :KeReleaseMutant-$80010000                          // 131
    .word :KeReleaseSemaphore-$80010000                       // 132
    .word :KeRemoveByKeyDeviceQueue-$80010000             // 133 KeRemoveByKeyDeviceQueue
    .word :KeRemoveDeviceQueue-$80010000                  // 134 KeRemoveDeviceQueue
    .word :KeRemoveEntryDeviceQueue-$80010000             // 135 KeRemoveEntryDeviceQueue
    .word :KeRemoveQueue-$80010000                        // 136 KeRemoveQueue
    .word :KeRemoveQueueDpc-$80010000                         // 137
    .word :KeResetEvent-$80010000                             // 138
    .word :KeRestoreFloatingPointState-$80010000          // 139 KeRestoreFloatingPointState
    .word :KeResumeThread-$80010000                           // 140
    .word :KeRundownQueue-$80010000                       // 141 KeRundownQueue
    .word :KeSaveFloatingPointState-$80010000             // 142 KeSaveFloatingPointState
    .word :KeSetBasePriorityThread-$80010000                  // 143
    .word :KeSetDisableBoostThread-$80010000                  // 144
    .word :KeSetEvent-$80010000                               // 145
    .word :KeSetEventBoostPriority-$80010000                  // 146
    .word :KeSetPriorityProcess-$80010000                 // 147 KeSetPriorityProcess
    .word :KeSetPriorityThread-$80010000                      // 148
    .word :KeSetTimer-$80010000                               // 149
    .word :KeSetTimerEx-$80010000                             // 150
    .word :KeStallExecutionProcessor-$80010000                // 151
    .word :KeSuspendThread-$80010000                          // 152
    .word :KeSynchronizeExecution-$80010000                   // 153
    .word :K.SystemTime-$80010000                             // 154 KeSystemTime
    .word :KeTestAlertThread-$80010000                        // 155
    .word :K.Ticks-$80010000                                  // 156 KeTickCount
    .word :TimeIncrement-$80010000                            // 157 KeTimeIncrement
    .word :KeWaitForMultipleObjects-$80010000                 // 158
    .word :KeWaitForSingleObject-$80010000                    // 159
    .word :KfRaiseIrql-$80010000                              // 160
    .word :KfLowerIrql-$80010000                              // 161
    .word :K.BugCheck-$80010000                               // 162 KiBugCheckData
    .word :KiUnlockDispatcherDatabase-$80010000               // 163
    .word :K.LaunchData-$80010000                             // 164 LaunchDataPage
    .word :MmAllocateContiguousMemory-$80010000               // 165
    .word :MmAllocateContiguousMemoryEx-$80010000             // 166
    .word :MmAllocateSystemMemory-$80010000                   // 167
    .word :MmClaimGpuInstanceMemory-$80010000                 // 168
    .word :MmCreateKernelStack-$80010000                      // 169
    .word :MmDeleteKernelStack-$80010000                      // 170
    .word :MmFreeContiguousMemory-$80010000                   // 171
    .word :MmFreeSystemMemory-$80010000                       // 172
    .word :MmGetPhysicalAddress-$80010000                     // 173
    .word :MmIsAddressValid-$80010000                         // 174
    .word :MmLockUnlockBufferPages-$80010000                  // 175
    .word :MmLockUnlockPhysicalPage-$80010000                 // 176
    .word :MmMapIoSpace-$80010000                             // 177
    .word :MmPersistContiguousMemory-$80010000                // 178
    .word :MmQueryAddressProtect-$80010000                    // 179
    .word :MmQueryAllocationSize-$80010000                    // 180
    .word :MmQueryStatistics-$80010000                        // 181
    .word :MmSetAddressProtect-$80010000                      // 182
    .word :MmUnmapIoSpace-$80010000                           // 183
    .word :NtAllocateVirtualMemory-$80010000                  // 184
    .word :NtCancelTimer-$80010000                            // 185
    .word :NtClearEvent-$80010000                             // 186
    .word :NtClose-$80010000                                  // 187
    .word :NtCreateDirectoryObject-$80010000              // 188 NtCreateDirectoryObject
    .word :NtCreateEvent-$80010000                            // 189
    .word :NtCreateFile-$80010000                             // 190 NtCreateFile
    .word :NtCreateIoCompletion-$80010000                 // 191 NtCreateIoCompletion
    .word :NtCreateMutant-$80010000                           // 192
    .word :NtCreateSemaphore-$80010000                        // 193
    .word :NtCreateTimer-$80010000                            // 194
    .word :NtDeleteFile-$80010000                             // 195 NtDeleteFile
    .word :NtDeviceIoControlFile-$80010000                    // 196 NtDeviceIoControlFile
    .word :NtDuplicateObject-$80010000                        // 197
    .word :NtFlushBuffersFile-$80010000                       // 198 NtFlushBuffersFile
    .word :NtFreeVirtualMemory-$80010000                      // 199
    .word :NtFsControlFile-$80010000                          // 200 NtFsControlFile
    .word :NtOpenDirectoryObject-$80010000                // 201 NtOpenDirectoryObject
    .word :NtOpenFile-$80010000                               // 202 NtOpenFile
    .word :NtOpenSymbolicLinkObject-$80010000                 // 203 NtOpenSymbolicLinkObject
    .word :NtProtectVirtualMemory-$80010000                   // 204
    .word :NtPulseEvent-$80010000                             // 205
    .word :NtQueueApcThread-$80010000                         // 206
    .word :NtQueryDirectoryFile-$80010000                     // 207 NtQueryDirectoryFile
    .word :NtQueryDirectoryObject-$80010000               // 208 NtQueryDirectoryObject
    .word :NtQueryEvent-$80010000                             // 209
    .word :NtQueryFullAttributesFile-$80010000                // 210 NtQueryFullAttributesFile
    .word :NtQueryInformationFile-$80010000                   // 211 NtQueryInformationFile
    .word :NtQueryIoCompletion-$80010000                  // 212 NtQueryIoCompletion
    .word :NtQueryMutant-$80010000                            // 213
    .word :NtQuerySemaphore-$80010000                         // 214
    .word :NtQuerySymbolicLinkObject-$80010000                // 215 NtQuerySymbolicLinkObject
    .word :NtQueryTimer-$80010000                             // 216
    .word :NtQueryVirtualMemory-$80010000                     // 217
    .word :NtQueryVolumeInformationFile-$80010000             // 218 NtQueryVolumeInformationFile
    .word :NtReadFile-$80010000                               // 219 NtReadFile
    .word :NtReadFileScatter-$80010000                    // 220 NtReadFileScatter
    .word :NtReleaseMutant-$80010000                          // 221
    .word :NtReleaseSemaphore-$80010000                       // 222
    .word :NtRemoveIoCompletion-$80010000                 // 223 NtRemoveIoCompletion
    .word :NtResumeThread-$80010000                           // 224
    .word :NtSetEvent-$80010000                               // 225
    .word :NtSetInformationFile-$80010000                     // 226 NtSetInformationFile
    .word :NtSetIoCompletion-$80010000                    // 227 NtSetIoCompletion
    .word :NtSetSystemTime-$80010000                          // 228
    .word :NtSetTimerEx-$80010000                             // 229
    .word :NtSignalAndWaitForSingleObjectEx-$80010000         // 230
    .word :NtSuspendThread-$80010000                          // 231
    .word :NtUserIoApcDispatcher-$80010000                    // 232
    .word :NtWaitForSingleObject-$80010000                    // 233
    .word :NtWaitForSingleObjectEx-$80010000                  // 234
    .word :NtWaitForMultipleObjectsEx-$80010000               // 235
    .word :NtWriteFile-$80010000                              // 236 NtWriteFile
    .word :NtWriteFileGather-$80010000                    // 237 NtWriteFileGather
    .word :NtYieldExecution-$80010000                         // 238
    .word :ObCreateObject-$80010000                           // 239
    .word :ObDirectoryObjectType-$80010000                // 240 ObDirectoryObjectType
    .word :ObInsertObject-$80010000                           // 241
    .word :ObMakeTemporaryObject-$80010000                // 242 ObMakeTemporaryObject
    .word :ObOpenObjectByName-$80010000                   // 243 ObOpenObjectByName
    .word :ObOpenObjectByPointer-$80010000                    // 244
    .word :ObpObjectHandleTable-$80010000                 // 245 ObpObjectHandleTable
    .word :ObReferenceObjectByHandle-$80010000                // 246
    .word :ObReferenceObjectByName-$80010000              // 247 ObReferenceObjectByName
    .word :ObReferenceObjectByPointer-$80010000               // 248
    .word :ObSymbolicLinkObjectType-$80010000                 // 249 ObSymbolicLinkObjectType
    .word :ObfDereferenceObject-$80010000                     // 250
    .word :ObfReferenceObject-$80010000                       // 251
    .word :PhyGetLinkState-$80010000                      // 252 PhyGetLinkState
    .word :PhyInitialize-$80010000                        // 253 PhyInitialize
    .word :PsCreateSystemThread-$80010000                     // 254
    .word :PsCreateSystemThreadEx-$80010000                   // 255
    .word :PsQueryStatistics-$80010000                        // 256
    .word :PsSetCreateThreadNotifyRoutine-$80010000           // 257
    .word :PsTerminateSystemThread-$80010000                  // 258
    .word :PsThreadObjectType-$80010000                       // 259
    .word :RtlAnsiStringToUnicodeString-$80010000         // 260 RtlAnsiStringToUnicodeString
    .word :RtlAppendStringToString-$80010000              // 261 RtlAppendStringToString
    .word :RtlAppendUnicodeStringToString-$80010000       // 262 RtlAppendUnicodeStringToString
    .word :RtlAppendUnicodeToString-$80010000             // 263 RtlAppendUnicodeToString
    .word :RtlAssert-$80010000                            // 264 RtlAssert
    .word :RtlCaptureContext-$80010000                    // 265 RtlCaptureContext
    .word :RtlCaptureStackBackTrace-$80010000             // 266 RtlCaptureStackBackTrace
    .word :RtlCharToInteger-$80010000                     // 267 RtlCharToInteger
    .word :RtlCompareMemory-$80010000                         // 268
    .word :RtlCompareMemoryUlong-$80010000                    // 269
    .word :RtlCompareString-$80010000                         // 270
    .word :RtlCompareUnicodeString-$80010000              // 271 RtlCompareUnicodeString
    .word :RtlCopyString-$80010000                        // 272 RtlCopyString
    .word :RtlCopyUnicodeString-$80010000                 // 273 RtlCopyUnicodeString
    .word :RtlCreateUnicodeString-$80010000               // 274 RtlCreateUnicodeString
    .word :RtlDowncaseUnicodeChar-$80010000               // 275 RtlDowncaseUnicodeChar
    .word :RtlDowncaseUnicodeString-$80010000             // 276 RtlDowncaseUnicodeString
    .word :RtlEnterCriticalSection-$80010000                  // 277
    .word :RtlEnterCriticalSectionAndRegion-$80010000         // 278
    .word :RtlEqualString-$80010000                           // 279
    .word :RtlEqualUnicodeString-$80010000                // 280 RtlEqualUnicodeString
    .word :RtlExtendedIntegerMultiply-$80010000               // 281
    .word :RtlExtendedLargeIntegerDivide-$80010000            // 282
    .word :RtlExtendedMagicDivide-$80010000               // 283 RtlExtendedMagicDivide
    .word :RtlFillMemory-$80010000                            // 284
    .word :RtlFillMemoryUlong-$80010000                       // 285
    .word :RtlFreeAnsiString-$80010000                    // 286 RtlFreeAnsiString
    .word :RtlFreeAnsiString-$80010000                    // 287 RtlFreeUnicodeString
    .word :RtlGetCallersAddress-$80010000                 // 288 RtlGetCallersAddress
    .word :RtlInitAnsiString-$80010000                        // 289
    .word :RtlInitUnicodeString-$80010000                     // 290
    .word :RtlInitializeCriticalSection-$80010000             // 291
    .word :RtlIntegerToChar-$80010000                     // 292 RtlIntegerToChar
    .word :RtlIntegerToUnicodeString-$80010000            // 293 RtlIntegerToUnicodeString
    .word :RtlLeaveCriticalSection-$80010000                  // 294
    .word :RtlLeaveCriticalSectionAndRegion-$80010000         // 295
    .word :RtlLowerChar-$80010000                             // 296
    .word :RtlMapGenericMask-$80010000                    // 297 RtlMapGenericMask
    .word :RtlMoveMemory-$80010000                            // 298
    .word :RtlMultiByteToUnicodeN-$80010000               // 299 RtlMultiByteToUnicodeN
    .word :RtlMultiByteToUnicodeSize-$80010000            // 300 RtlMultiByteToUnicodeSize
    .word :RtlNtStatusToDosError-$80010000                    // 301
    .word :RtlRaiseException-$80010000                    // 302 RtlRaiseException
    .word :RtlRaiseStatus-$80010000                           // 303
    .word :RtlTimeFieldsToTime-$80010000                      // 304
    .word :RtlTimeToTimeFields-$80010000                      // 305
    .word :RtlTryEnterCriticalSection-$80010000               // 306
    .word :RtlUlongByteSwap-$80010000                         // 307
    .word :RtlUnicodeStringToAnsiString-$80010000         // 308 RtlUnicodeStringToAnsiString
    .word :RtlUnicodeStringToInteger-$80010000            // 309 RtlUnicodeStringToInteger
    .word :RtlUnicodeToMultiByteN-$80010000               // 310 RtlUnicodeToMultiByteN
    .word :RtlUnicodeToMultiByteSize-$80010000            // 311 RtlUnicodeToMultiByteSize
    .word :RtlUnwind-$80010000                            // 312 RtlUnwind
    .word :RtlUpcaseUnicodeChar-$80010000                 // 313 RtlUpcaseUnicodeChar
    .word :RtlUpcaseUnicodeString-$80010000               // 314 RtlUpcaseUnicodeString
    .word :RtlUpcaseUnicodeToMultiByteN-$80010000         // 315 RtlUpcaseUnicodeToMultiByteN
    .word :RtlUpperChar-$80010000                             // 316
    .word :RtlUpperString-$80010000                       // 317 RtlUpperString
    .word :RtlUshortByteSwap-$80010000                        // 318
    .word :RtlWalkFrameChain-$80010000                    // 319 RtlWalkFrameChain
    .word :RtlZeroMemory-$80010000                            // 320
    .word :XboxEEPROMKey-$80010000                        // 321 XboxEEPROMKey
    .word :K.Hardware-$80010000                           // 322 XboxHardwareInfo
    .word :K.DiskKey-$80010000                            // 323 XboxHDKey
    .word :KernelVersion-$80010000                            // 324 XboxKrnlVersion
    .word :XboxSignatureKey-$80010000                     // 325 XboxSignatureKey
    .word :XeImageFileName-$80010000                          // 326 XeImageFileName
    .word :XeLoadSection-$80010000                            // 327 XeLoadSection
    .word :XeUnloadSection-$80010000                          // 328 XeUnloadSection
    .word :READ_PORT_BUFFER_UCHAR-$80010000               // 329 READ_PORT_BUFFER_UCHAR
    .word :READ_PORT_BUFFER_USHORT-$80010000              // 330 READ_PORT_BUFFER_USHORT
    .word :READ_PORT_BUFFER_ULONG-$80010000               // 331 READ_PORT_BUFFER_ULONG
    .word :WRITE_PORT_BUFFER_UCHAR-$80010000              // 332 WRITE_PORT_BUFFER_UCHAR
    .word :WRITE_PORT_BUFFER_USHORT-$80010000             // 333 WRITE_PORT_BUFFER_USHORT
    .word :WRITE_PORT_BUFFER_ULONG-$80010000              // 334 WRITE_PORT_BUFFER_ULONG
    .word :XcSHAInit-$80010000                            // 335 XcSHAInit
    .word :XcSHAUpdate-$80010000                          // 336 XcSHAUpdate
    .word :XcSHAFinal-$80010000                           // 337 XcSHAFinal
    .word :XcRC4Key-$80010000                             // 338 XcRC4Key
    .word :XcRC4Crypt-$80010000                           // 339 XcRC4Crypt
    .word :XcHMAC-$80010000                               // 340 XcHMAC
    .word :XcPKEncPublic-$80010000                        // 341 XcPKEncPublic
    .word :XcPKDecPrivate-$80010000                       // 342 XcPKDecPrivate
    .word :XcPKGetKeyLen-$80010000                        // 343 XcPKGetKeyLen
    .word :XcVerifyPKCS1Signature-$80010000               // 344 XcVerifyPKCS1Signature
    .word :XcModExp-$80010000                             // 345 XcModExp
    .word :XcDESKeyParity-$80010000                       // 346 XcDESKeyParity
    .word :XcKeyTable-$80010000                           // 347 XcKeyTable
    .word :XcBlockCrypt-$80010000                         // 348 XcBlockCrypt
    .word :XcBlockCryptCBC-$80010000                      // 349 XcBlockCryptCBC
    .word :XcCryptService-$80010000                       // 350 XcCryptService
    .word :XcUpdateCrypto-$80010000                       // 351 XcUpdateCrypto
    .word :RtlRip-$80010000                               // 352 RtlRip
    .word :XboxLANKey-$80010000                           // 353 XboxLANKey
    .word :XboxAlternateSignatureKeys-$80010000           // 354 XboxAlternateSignatureKeys
    .word :XePublicKeyData-$80010000                      // 355 XePublicKeyData
    .word :K.VideoCable-$80010000                         // 356 HalBootSMCVideoMode
    .word :IdexChannelObject-$80010000                    // 357 IdexChannelObject
    .word :HalIsResetOrShutdownPending-$80010000          // 358 HalIsResetOrShutdownPending
    .word :IoMarkIrpMustComplete-$80010000                // 359 IoMarkIrpMustComplete
    .word :HalInitiateShutdown-$80010000                  // 360 HalInitiateShutdown
    .word :RtlSnprintf-$80010000                          // 361 RtlSnprintf
    .word :RtlSprintf-$80010000                           // 362 RtlSprintf
    .word :RtlVsnprintf-$80010000                         // 363 RtlVsnprintf
    .word :RtlVsprintf-$80010000                          // 364 RtlVsprintf
    .word :HalEnableSecureTrayEject-$80010000             // 365 HalEnableSecureTrayEject
    .word :HalWriteSMCScratchRegister-$80010000           // 366 HalWriteSMCScratchRegister
    .word :Missing-$8000fe91                              // 367
    .word :Missing-$8000fe90                              // 368
    .word :Missing-$8000fe8f                              // 369
    .word :Missing-$8000fe8e                              // 370
    .word :Missing-$8000fe8d                              // 371
    .word :Missing-$8000fe8c                              // 372
    .word :Missing-$8000fe8b                              // 373
    .word :MmAllocateSystemMemory-$80010000               // 374 MmDbgAllocateMemory
    .word :MmFreeSystemMemory-$80010000                   // 375 MmDbgFreeMemory
    .word :MmDbgQueryAvailablePages-$80010000             // 376 MmDbgQueryAvailablePages
    .word :MmDbgReleaseAddress-$80010000                  // 377 MmDbgReleaseAddress
    .word :MmDbgWriteCheck-$80010000                      // 378 MmDbgWriteCheck
Exports.end:
