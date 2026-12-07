using 'main.bicep'

// Set both before deploying; nothing personal or key material is committed.
param operatorIpCidr = readEnvironmentVariable('BLOGBERT_OPERATOR_IP_CIDR')
param adminSshPublicKey = readEnvironmentVariable('BLOGBERT_SSH_PUBLIC_KEY')
