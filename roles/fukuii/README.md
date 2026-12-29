# ethpandaops.general.fukuii

Setup [fukuii](https://github.com/chippr-robotics/fukuii), an Ethereum execution layer client by Chippr Robotics.

## Requirements

You'll need docker on the target system. Make sure to install it upfront.

## Role Variables

Default variables are defined in [defaults/main.yaml](defaults/main.yaml)

### Custom networks

fukuii has the `eth`, `sepolia` and `hoodi` networks built in. For any other network set `fukuii_genesis_path` to a geth-style `genesis.json` on the target system:

```yaml
fukuii_genesis_path: /data/ethereum-network-config/genesis.json
```

The role translates it with [files/genesis-to-fukuii.sh](files/genesis-to-fukuii.sh), which needs `jq`. A fork in the genesis that the script doesn't know fails the play, because a node that ignored it would split from the network.

### Peers

fukuii looks up peers over discv4 only. On a network whose nodes run discv5 only, list some of them in `fukuii_static_nodes`:

```yaml
fukuii_static_nodes:
  - enode://<node id>@<ip>:30303
```

## Dependencies

You'll need docker to run this role. One way of installing docker could be via ansible galaxy with the following dependencies set within `requirements.yaml`:

```yaml
roles:
- src: geerlingguy.docker
  version: latest
- src: geerlingguy.pip
  version: latest
```

## Example Playbook

Your playbook could look like this:

```yaml
- hosts: localhost
  become: true
  roles:
  - role: geerlingguy.docker
  - role: geerlingguy.pip
    pip_install_packages:
    - name: docker
  - role: ethpandaops.general.fukuii
  - role: ethpandaops.general.teku
```
