#!/bin/bash
# Runs doctor.sh with a made-up home folder and made-up ssh programs.
# The real ~/.ssh is never read and no real agent is asked.

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
failures=0

mkdir -p "$work/bin" "$work/full/.ssh/old" "$work/empty/.ssh"

cat > "$work/bin/ssh" <<'STUB'
#!/bin/bash
echo 'OpenSSH_made_up' >&2
STUB
cat > "$work/bin/pgrep" <<'STUB'
#!/bin/bash
echo 12345
STUB
# As ssh-add -l does: 0 lists identities, 1 has none, 2 cannot reach the agent (on stderr).
cat > "$work/bin/ssh-add" <<'STUB'
#!/bin/bash
if [[ $AGENT_STATUS == 2 ]]; then
	echo "$AGENT_SAYS" >&2
else
	echo "$AGENT_SAYS"
fi
exit "$AGENT_STATUS"
STUB
chmod +x "$work/bin/ssh" "$work/bin/pgrep" "$work/bin/ssh-add"

echo 'made up, not a key' > "$work/full/.ssh/first"
echo 'made up, not a key' > "$work/full/.ssh/first.pub"
echo 'made up, not a key' > "$work/full/.ssh/second.pub"
echo 'made up, not a key' > "$work/full/.ssh/old/nested.pub"
cat > "$work/full/.ssh/known_hosts" <<'HOSTS'
git.example.test ssh-ed25519 made-up
example.test ssh-ed25519 made-up

git.example.test ssh-rsa made-up
|1|made-up|made-up ssh-ed25519 made-up
last.example.test ssh-ed25519 made-up
HOSTS

# run <home> <agent status> <what the agent says>
run() {
	output=$(HOME="$work/$1" AGENT_STATUS=$2 AGENT_SAYS=$3 PATH="$work/bin:$PATH" "$here/../doctor.sh")
}
# lines <count> <exact line> <what is checked>
lines() {
	local count
	count=$(grep -Fxc -e "$2" <<<"$output")
	if [[ $count == "$1" ]]; then
		printf 'ok - %s\n' "$3"
	else
		printf 'not ok - %s: expected %s, found %s of: %s\n' "$3" "$1" "$count" "$2"
		failures=$((failures + 1))
	fi
}

no_agent='Could not open a connection to your authentication agent.'
no_identities='The agent has no identities.'
identity='256 SHA256:made-up someone@example.test (ED25519)'
# shellcheck disable=SC2088
advice='agent has no identities: please add with "ssh-add ~/.ssh/{ssh-key-name}"'

run full 2 "$no_agent"
lines 1 'current public keys:' 'public keys are found'
lines 1 "$work/full/.ssh/first.pub" 'the first public key is listed'
lines 1 "$work/full/.ssh/second.pub" 'the second public key is listed'
lines 0 "$work/full/.ssh/first" 'a file that is not .pub is not listed'
lines 0 "$work/full/.ssh/old/nested.pub" 'a key in a folder below is not listed'
lines 1 'git.example.test' 'a host with two keys is listed once'
lines 1 'example.test' 'a host whose name is inside an earlier one is listed'
lines 1 'last.example.test' 'the last host is listed'
lines 0 '' 'an empty line is not a host'
lines 0 'current ssh-identities:' 'an agent error is not an identity'
lines 1 "unable to list identities: $no_agent" 'an agent error is shown as an error'

run full 1 "$no_identities"
lines 1 "$advice" 'an agent without identities gets the advice'
lines 0 'current ssh-identities:' 'an agent without identities lists none'

run full 0 "$identity"
lines 1 'current ssh-identities:' 'identities are announced'
lines 1 "$identity" 'an identity is listed'

run empty 1 "$no_identities"
lines 0 'current public keys:' 'a folder without public keys lists none'

printf '%s failed\n' "$failures"
[[ $failures == 0 ]]
