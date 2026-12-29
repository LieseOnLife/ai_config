---
name: terraform
description: Saje's Terraform style. Use when writing, refactoring or reviewing Terraform, or turning existing settings (an export, a backup, a console's config) into Terraform.
---

# Terraform

A repo's own conventions win where they differ (`cloud-inventory` has its own skill). Working example of all three rules: `LieseOnLife/homelab_config`, `terraform/network`.

## Three rules

### 1. Bulk config lives in YAML
Lists of things (networks, rules, ports, users, devices) go in YAML files beside the `.tf` files, one file per subject. HCL holds the logic: defaults, derived values, resources. Adding one more of something is a YAML-only change.

```hcl
locals {
  config = merge([
    for file in fileset(path.module, "*.yaml") : yamldecode(file("${path.module}/${file}"))
  ]...)
}
```

- Key each map by a stable, readable name. It becomes the `for_each` key, so renaming it replaces the resource.
- YAML refers to other things by that name (`vlan: iot`), and HCL turns the name into an ID.
- Leave defaults out of the YAML and fill them in HCL with `try(each.value.x, default)`. Comment the optional keys at the top of the file.
- Repeat a value with a YAML anchor (`&name`, `*name`); anchors work within one file.
- Secrets stay in variables, write-only arguments (`*_wo`) where the provider has them.

### 2. One resource block per kind of thing
Give each kind of thing one block with `for_each`, and its own section in the YAML. A kind is what Saje would call it, so one resource type can have several: a gateway, switches and access points are all `unifi_device`, and each gets its own block. Within a kind, when entries differ only in arguments, build one map in `locals` (generated entries merged with the YAML ones) and set the differences with `try()` or `can()`. Repeated nested blocks use `dynamic`.

A kind with only one instance (the gateway) is written out directly in HCL, with no `for_each` and no YAML.

In a shared block, spell out defaults (`try(each.value.log, false)`) rather than `null`. Many providers keep an unset optional value from the last apply, so an entry that changes shape would carry leftovers. When an entry can change kind (allow to block), put the kind in its key, so Terraform replaces it.

### 3. Dependencies are inline references
Order comes from using another resource's attribute, so the reference that needs the ID also creates the dependency.

**Loop over the resource when you can.** When there is one B per A (or per some of the As), B's `for_each` is A itself. `each.value` is then the real A, and B's own settings come from the config by `each.key`:

```hcl
resource "type_b" "all" {
  for_each = type_a.all
  a_id     = each.value.id
  size     = local.config.things[each.key].size
}
```

For some of the As, filter on the config: `{ for name, a in type_a.all : name => a if try(local.config.things[name].flag, false) }`. The keys have to be known at plan time, so a filter on an attribute the provider computes fails. Lists in `locals` loop over the resource the same way. Loop over the YAML when B has its own entries that pick an A by name (`vlan: iot`), and index A by that name.

| Need | Inline form |
|---|---|
| One B per A | `for_each = type_a.all`, then `a_id = each.value.id` |
| B picks an A by name | `a_id = type_a.all[each.value.a].id` |
| B must wait for C, which already uses A | Read A's ID back from C: `a_id = type_c.all[key].a_id` |
| A list of members | `[for name, a in type_a.all : a.id if try(local.config.things[name].flag, false)]` |

Reading an ID back from C replaces most `depends_on`. In the example, VLANs read their zone ID back from the firewall policies, so no VLAN joins a zone before its rules exist. Put a one-line comment on it, since the reason isn't visible in the code. `depends_on` is left for a dependency no attribute carries; comment why.

None of these order a removal: deleting C and moving B off it in one apply can delete C first. Document it as two applies.

Index by name (`type_a.all[each.value.a]`) and keep `try()` away from that lookup: a typo then fails the plan instead of silently becoming `null`. Use `can(each.value.a) ? type_a.all[each.value.a].id : null` for an optional reference.

`try()` and `can()` also hide a misspelled or blank key, and the default they fall back to can open access (`internet_acess: false` leaves the internet on). Check the whole YAML in one place: list each section's allowed keys, collect every unknown key, `null` and empty list as a path, and fail on them in an `output` with a `precondition`, which stops the plan without adding a resource. Check the YAML itself, since a merged map can drop a bad entry before a resource sees it. `validation.tf` in the example does this.

## Turning existing settings into Terraform

1. **Read the source without printing secrets.** Redact by field name before any output, including config files embedded in a field (VPN profiles) and raw device dumps. Work in a `chmod 700` folder outside the repo and delete it at the end.
2. **Sort every item** into carried, fixed or left out. Settings collect workarounds, so look for rules that never match, objects nothing uses, and items that contradict each other, and fix those rather than copy them. Where the repo and the source disagree, the repo wins, including the defaults its HCL fills in; the source only adds what the repo leaves unset.
3. **Write it** by the three rules.
4. **Compare by script.** Load the YAML and the source, and print every difference and every item left out. Done when each line is "same" or has a reason in the PR.
5. **Scan for secrets.** Search the tracked files for every secret value in the source, by exact match.

## Checks

Run `terraform fmt -recursive -check` and `terraform validate`. Unknown keys inside object-typed arguments pass `validate` silently, so compare those with `terraform providers schema -json`.

**The tests ship in the same PR**, in a `tests/` folder inside the module, with the commands in the README. They mock the provider, so they need no credentials. The example's `tests/` has both files:

- **`tests/<module>.tftest.hcl`**, which `terraform test` finds by itself: `mock_provider`, fake variables, and one assert per behaviour with a message saying what should hold. Assert what stays true when someone adds an entry to the YAML (every zone pair without an allow rule is blocked), rather than counts or full lists of names. Mocks invent values for unset computed attributes, so assert "unset" on the YAML or locals.
- **`tests/scenarios.sh`**, for whatever needs different YAML. It edits a scratch copy of a small made-up config in `tests/example/`, never the real YAML, so adopting a device or adding an entry can't break the tests. It fails if an edit matched nothing:
  - Edits that should work: add one of each kind, remove each optional part.
  - Mistakes that should stop the plan: a typo in each kind of name, and a misspelled key or empty value wherever it would widen access. Check for the expected error text, because a plan can fail for the wrong reason.
  - Order: `terraform graph -type=plan` still has the path you replaced `depends_on` with.

Done when both pass, and each fails once you break the code it guards.

**Then go to a real `plan` or `apply`.** Once the mocked tests pass, only the real API can tell you more, so hand Saje the first apply instead of another review round. The YAML check catches ordinary typos and blank values; document odd layouts it can't see rather than chase them.

A mocked apply says nothing about the real API. Read the provider's source for create and update behaviour, above all for things that must exist first (an adopted device, a capable access point), and say in the PR what only a real apply can show.
