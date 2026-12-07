// VNet Flow Logs, deployed into NetworkWatcherRG. The watcher is shared: never create it.
import { tags } from 'shared.bicep'

param location string
param vnetId string
param storageAccountId string

resource watcher 'Microsoft.Network/networkWatchers@2024-05-01' existing = {
  name: 'NetworkWatcher_${location}'
}

// No flowAnalyticsConfiguration: Traffic Analytics stays off.
resource flowLog 'Microsoft.Network/networkWatchers/flowLogs@2024-05-01' = {
  parent: watcher
  name: 'fl-blogbert-vnet'
  location: location
  tags: tags
  properties: {
    targetResourceId: vnetId
    storageId: storageAccountId
    enabled: true
    format: { type: 'JSON', version: 2 }
    retentionPolicy: { enabled: true, days: 7 }
  }
}
