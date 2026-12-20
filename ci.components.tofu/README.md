The mediawiki-quickstart project's "Application Credentials" from Horizon are needed to use Tofu to manage its VPS instances

Get them here:

https://horizon.wikimedia.org/identity/application_credentials/

Export these two vars in your shell before using `./run`. They are secret, so they are not kept in a file in this repo:
```bash
export OS_APPLICATION_CREDENTIAL_ID=...
export OS_APPLICATION_CREDENTIAL_SECRET=...
```

`./run` stops with an error if either one is not set

Once those vars are set, you can use the `./run` script to bring up a Tofu Docker environment synced with the mediawiki-quickstart project:
```bash
cd ci.components.tofu
./run
```

After `./run`, you can use `tofu` commands, but unless you are bringing up the VPS for the first time, you will likely want to run the `./generate_imports_file` script first:
```bash
./generate_imports_file   # This should intially show items to import, but no items to be changed - something like "Plan: 4 to import, 0 to add, 0 to change, 0 to destroy."
tofu apply                # Perform the imports mentioned in the comment above

tofu show        # Now Tofu can show the detailed view of the imported items
tofu state list  # Or a summary
```

You can then run more serious commands like:
```bash
tofu destroy   # Tear down and delete the instance and storage outlined in our `main.tf` ( THIS NUKES EVERYTHING! ) - Be sure after you destroy you also delete any `imports.tf`
tofu plan      # View changes which "tofu apply" would make ( if you made tweaks to `main.tf` )
tofu apply     # Make changes. If we've run `tofu destroy`, or destroyed our instance and volume in the Horizon web UI, this would bring it all back up from scratch!
```

The versions and checksums of the Tofu plugins are locked in `.terraform.lock.hcl`. `./run` mounts it read-only, and Tofu refuses a plugin download that doesn't match it

To update a plugin, change its version in `main.tf` if needed, then delete the lock file and regenerate it outside `./run`. This needs no credentials:
```bash
cd ci.components.tofu
rm .terraform.lock.hcl
docker run --rm --platform linux/amd64 --entrypoint tofu -u "$(id -u):$(id -g)" -v "$(pwd):/w" -w /w ghcr.io/montehurd/mediawiki-docker-images/tofu:latest providers lock -platform=linux_amd64
```

Then review the change to `.terraform.lock.hcl` and commit it

## Restarting the server

Both commands abandon the run in progress. The next run starts by pulling the latest commit

To start a new run right away, for example to test a commit you just pushed:
```bash
ssh ci-components-2.mediawiki-quickstart.eqiad1.wikimedia.cloud sudo systemctl restart selenium-test
```

Stopping the `selenium-test` service also restarts Docker and the results server

To reboot the server:
```bash
ssh ci-components-2.mediawiki-quickstart.eqiad1.wikimedia.cloud sudo reboot
```
