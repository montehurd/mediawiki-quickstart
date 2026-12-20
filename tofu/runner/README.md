The `ci-runner` VPS instance runs this repo's GitLab pipeline (`.gitlab-ci.yml`) as a GitLab runner. The files here let Tofu manage that instance

It works the same way as [`tofu/components`](../components/README.md), which covers the two credential vars, `./run`, `./generate_imports_file`, the `tofu` commands and the plugin lock file. Use them from this folder:
```bash
cd tofu/runner
./run
```

## The runner token

On its first boot the instance installs Docker and the runner, then registers the runner with GitLab. For that it needs a runner authentication token, which GitLab gives out once, when a runner is created

This creates the runner in GitLab and exports its token for `./run` without showing it. The token is secret, so it is not kept in a file in this repo. It needs `jq`, and `glab` logged in to gitlab.wikimedia.org:
```bash
export TF_VAR_gitlab_runner_token=$(glab api --hostname gitlab.wikimedia.org -X POST user/runners \
  -f runner_type=project_type -f project_id=95 \
  -f description=ci-runner -f tag_list=mediawiki-quickstart-ci \
  -f run_untagged=false -f access_level=ref_protected | jq -r .token)
```

- `project_id=95` is this project
- `tag_list` is the tag the jobs in `.gitlab-ci.yml` ask for
- `access_level=ref_protected` limits the runner to pipelines on protected branches. `not_protected` lets it run them all

Run it once, as each run creates another runner. Then check that the var holds a token:
```bash
[[ "$TF_VAR_gitlab_runner_token" == glrt-* ]] && echo set || echo "not set"
```

Runners are listed under "Runners" here, where one can also be created or an old one deleted:

https://gitlab.wikimedia.org/repos/test-platform/mediawiki-quickstart/-/settings/ci_cd

Tofu only uses the token when it creates the instance, so the var can stay unset the rest of the time

The token becomes part of the instance's user data, which members of the Horizon project and root on the instance can read. To keep it out of there, leave the var unset when creating the instance, then register the runner by hand. This prompts for the token:
```bash
ssh ci-runner.mediawiki-quickstart.eqiad1.wikimedia.cloud
sudo gitlab-runner register --url https://gitlab.wikimedia.org --executor shell
```

## After creating the instance

The first boot takes several minutes and can end with a reboot. To see how it went and whether the runner can reach GitLab:
```bash
ssh ci-runner.mediawiki-quickstart.eqiad1.wikimedia.cloud
sudo cloud-init status --long
sudo gitlab-runner verify
```

Jobs run as the `gitlab-runner` user, which can use Docker and can use `sudo` only to restart Docker
