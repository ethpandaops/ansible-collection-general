#!/bin/sh
# Translate a geth-style genesis.json for fukuii, which has no geth-genesis mode.
#
# Usage: genesis-to-fukuii.sh <genesis.json> <output genesis.json> <path of the output inside the container>
#
# Writes fukuii's own genesis file and prints, one per line, the -D flags that set the chain id, fork schedule and
# blob schedule on fukuii's blank "hive" network. Same mapping as the fukuii launcher in ethereum-package.
set -eu
G=$1
OUT=$2
CONTAINER_PATH=$3
P=fukuii.blockchains.hive

# fukuii reads header quantities as hex; the generator writes some (timestamp) as decimal
# strings. q turns a decimal string or number into 0x-hex and leaves 0x-values alone.
jq 'def tohex: if . == 0 then "0x0" else "0x" + ([recurse(if . >= 16 then (. / 16 | floor) else empty end) | . % 16] | reverse | map("0123456789abcdef"[.:.+1]) | join("")) end;
    def q: if type == "number" then tohex elif type == "string" and . != "" and (startswith("0x") | not) then (tonumber | tohex) else . end;
{
  difficulty: (.difficulty | q), gasLimit: (.gasLimit | q),
  nonce: (.nonce // "0x0000000000000000"), timestamp: ((.timestamp // "0x0") | q),
  coinbase: (.coinbase // "0x0000000000000000000000000000000000000000"),
  mixHash: (.mixHash // .mixhash // "0x0000000000000000000000000000000000000000000000000000000000000000"),
  extraData: (if (.extraData // "") == "" then "0x" else .extraData end), gasUsed: ((.gasUsed // "0x0") | q),
  parentHash: (.parentHash // "0x0000000000000000000000000000000000000000000000000000000000000000"),
  baseFeePerGas: (.baseFeePerGas | q), excessBlobGas: (.excessBlobGas | q), blobGasUsed: (.blobGasUsed | q),
  slotNumber: .slotNumber,
  alloc: ((.alloc // {}) | to_entries | map({key: .key, value: ({balance: (.value.balance // "0"),
    code: .value.code, nonce: .value.nonce, storage: .value.storage} | with_entries(select(.value != null)))}) | from_entries)
} | with_entries(select(.value != null))' "$G" > "$OUT"

KNOWN='chainId homesteadBlock eip150Block eip155Block eip158Block byzantiumBlock constantinopleBlock petersburgBlock istanbulBlock muirGlacierBlock berlinBlock londonBlock arrowGlacierBlock grayGlacierBlock mergeNetsplitBlock terminalTotalDifficulty terminalTotalDifficultyPassed shanghaiTime cancunTime pragueTime osakaTime bpo1Time bpo2Time bpo3Time bpo4Time bpo5Time amsterdamTime bogotaTime depositContractAddress blobSchedule ethash daoForkSupport'
for k in $(jq -r '.config | keys[]' "$G"); do
  case " $KNOWN " in
    *" $k "*) ;;
    *) case "$k" in
         *Block|*Time) echo "fukuii: genesis sets $k, which this script does not map" >&2; exit 1 ;;
       esac ;;
  esac
done
# A fork scheduled at or past 2^63 is the generator's "never" (a far-future epoch); fukuii
# reads fork times as signed 64-bit, so leave it unset rather than pass an overflowing value.
get() { jq -r --arg k "$1" '.config[$k] // empty | if type == "number" and . >= 9223372036854775807 then empty else tostring end' "$G"; }
put() { [ -n "$2" ] && echo "-D$P.$1=$2"; return 0; }
CHAIN_ID=$(get chainId)
put chain-id "$CHAIN_ID"
put network-id "$CHAIN_ID"
put custom-genesis-file "$CONTAINER_PATH"
put homestead-block-number "$(get homesteadBlock)"
put eip150-block-number "$(get eip150Block)"
put eip155-block-number "$(get eip155Block)"
put eip160-block-number "$(get eip158Block)"
put eip161-block-number "$(get eip158Block)"
put byzantium-block-number "$(get byzantiumBlock)"
put constantinople-block-number "$(get constantinopleBlock)"
put petersburg-block-number "$(get petersburgBlock)"
put istanbul-block-number "$(get istanbulBlock)"
put muir-glacier-block-number "$(get muirGlacierBlock)"
put berlin-block-number "$(get berlinBlock)"
put london-block-number "$(get londonBlock)"
put arrow-glacier-block-number "$(get arrowGlacierBlock)"
put gray-glacier-block-number "$(get grayGlacierBlock)"
put merge-netsplit-block-number "$(get mergeNetsplitBlock)"
put terminal-total-difficulty "$(get terminalTotalDifficulty)"
put shanghai-timestamp "$(get shanghaiTime)"
put cancun-timestamp "$(get cancunTime)"
put prague-timestamp "$(get pragueTime)"
put osaka-timestamp "$(get osakaTime)"
put bpo1-timestamp "$(get bpo1Time)"
put bpo2-timestamp "$(get bpo2Time)"
put bpo3-timestamp "$(get bpo3Time)"
put bpo4-timestamp "$(get bpo4Time)"
put bpo5-timestamp "$(get bpo5Time)"
put amsterdam-timestamp "$(get amsterdamTime)"
put bogota-timestamp "$(get bogotaTime)"
DEPOSIT=$(get depositContractAddress)
put deposit-contract-address "${DEPOSIT#0x}"
for fork in cancun prague bpo1 bpo2 bpo3 bpo4 bpo5; do
  put "blob-schedule.$fork.target" "$(jq -r --arg f $fork '.config.blobSchedule[$f].target // empty' "$G")"
  put "blob-schedule.$fork.max" "$(jq -r --arg f $fork '.config.blobSchedule[$f].max // empty' "$G")"
  put "blob-schedule.$fork.base-fee-update-fraction" "$(jq -r --arg f $fork '.config.blobSchedule[$f].baseFeeUpdateFraction // empty' "$G")"
done
