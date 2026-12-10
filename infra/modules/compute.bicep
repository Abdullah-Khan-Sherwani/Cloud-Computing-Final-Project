// The two private VMs; vm-app-01's identity gets its roles in appVmAccess.bicep and keyVault.bicep.
import { tags, vmNames } from 'shared.bicep'

param location string
param snetAppId string
param snetDataId string
param asgWebId string
param asgVaultId string

@description('Ed25519 public key for azureuser.')
param adminSshPublicKey string

param adminUsername string = 'azureuser'

@description('Pinned canonical/ubuntu-24_04-lts/server x64 Gen2 image version.')
param ubuntuImageVersion string = '24.04.202612030'

var vmDefs = [
  {
    name: vmNames.app
    suffix: 'app-01'
    subnetId: snetAppId
    privateIp: '10.11.1.4'
    asgId: asgWebId
    identity: 'SystemAssigned'
    cloudInit: loadTextContent('cloud-init/app.yaml')
  }
  {
    name: vmNames.data
    suffix: 'data-01'
    subnetId: snetDataId
    privateIp: '10.11.2.4'
    asgId: asgVaultId
    identity: 'None'
    cloudInit: loadTextContent('cloud-init/data.yaml')
  }
]

resource nics 'Microsoft.Network/networkInterfaces@2024-05-01' = [
  for def in vmDefs: {
    name: 'nic-${def.suffix}'
    location: location
    tags: tags
    properties: {
      ipConfigurations: [
        {
          name: 'ipconfig1'
          properties: {
            subnet: { id: def.subnetId }
            privateIPAllocationMethod: 'Static'
            privateIPAddress: def.privateIp
            applicationSecurityGroups: [{ id: def.asgId }]
          }
        }
      ]
    }
  }
]

resource vms 'Microsoft.Compute/virtualMachines@2024-07-01' = [
  for (def, i) in vmDefs: {
    name: def.name
    location: location
    tags: tags
    identity: { type: def.identity }
    properties: {
      hardwareProfile: { vmSize: 'Standard_B2ats_v2' }
      storageProfile: {
        imageReference: {
          publisher: 'canonical'
          offer: 'ubuntu-24_04-lts'
          sku: 'server'
          version: ubuntuImageVersion
        }
        osDisk: {
          name: 'osdisk-${def.name}'
          createOption: 'FromImage'
          diskSizeGB: 64
          deleteOption: 'Delete'
          managedDisk: { storageAccountType: 'Premium_LRS' }
        }
      }
      osProfile: {
        computerName: 'vm-${def.suffix}'
        adminUsername: adminUsername
        customData: base64(def.cloudInit)
        linuxConfiguration: {
          disablePasswordAuthentication: true
          ssh: {
            publicKeys: [
              {
                path: '/home/${adminUsername}/.ssh/authorized_keys'
                keyData: adminSshPublicKey
              }
            ]
          }
        }
      }
      networkProfile: {
        networkInterfaces: [{ id: nics[i].id }]
      }
    }
  }
]

output appPrincipalId string = vms[0].identity.principalId
