# C++ Migration Guide

Decision framework and patterns for migrating Blueprint logic to C++.

**Coding Standards:** All generated C++ must follow the consuming project's coding standards, if present (for example its own `docs/unreal-coding-standards.md`), otherwise Epic's Unreal standard — PascalCase, Allman braces, tabs, UPROPERTY/UFUNCTION on everything Blueprint-visible.

## When to Migrate

| Signal | Priority |
|--------|----------|
| Profiler shows BP overhead in hot path | High |
| Same logic duplicated across 5+ BPs | High |
| Tick function with heavy computation | High |
| Need base class for BP subclasses | Medium |
| Complex state machine with many branches | Medium |
| Simple event handler (overlap → action) | Don't migrate |
| Designer is actively iterating on logic | Don't migrate |

## Logic vs Cosmetic — What to Migrate

**The deciding factor is NOT the function name or node count. It is: does game logic depend on this value?**

### Moves to C++ (logic-driven)

Any operation where the value affects game state or other logic depends on it:
- Native state that hides an object during a game state change; Blueprint owns the UI visibility treatment. Native visibility mutation is appropriate when simulation depends on it.
- `SetLocation` to move an actor based on game state or player input — logic depends on position
- Native team/damage/status state; Blueprint owns the corresponding color, style, animation, and layout.
- State machines, branching, data processing, tick-driven computation
- Even a 2-node operation, if it's logic-driven, belongs in C++

### Stays in Blueprint (purely cosmetic)

Operations where NO other logic reads or reacts to the value:
- `SetColor` for decorative appearance nothing else checks — artist-owned
- `SetLocation/SetScale3D` to arrange mesh pieces for a door frame — decorative geometry
- `SetMaterial`, `SetStaticMesh`, `SetLightColor` for visual appearance — artist-owned
- `CreateDynamicMaterialInstance` + parameter setters — visual tuning
- Procedural geometry (door frames, wall segments) where no gameplay depends on positions
- Construction Script visual-sync nodes (see classification below)

**Key:** Separate state from rendering. Native owns state and simulation visibility where gameplay depends on it; Blueprint owns UI visibility, fades, styling, and other visual treatment of that state.

### Conversion Level Guidelines

**Minimal level:** Only migrate what is actively broken or measured as slow.

**Recommended level:** Migrate all logic-driven code. Keep purely cosmetic operations in BP.

**Everything level:** Migrate functionality within the ownership boundary; keep designer-owned presentation/defaults and visual-sync construction nodes in BP.

## Migration Outcomes

Not every Blueprint should be migrated. After analysis, classify into one of these outcomes:

| Outcome | When | Action |
|---------|------|--------|
| **Migrate** | BP has no C++ counterpart, logic belongs in C++ | Generate new C++ class, reparent BP |
| **Merge** | C++ class exists with partial overlap | Show diff, generate patch to extend existing C++ |
| **Improve** | C++ exists but BP has better/corrected logic | Show comparison, suggest C++ improvements |
| **Delete** | BP duplicates existing C++ exactly, or is garbage/unused | Recommend deletion with evidence |
| **Keep** | BP logic is appropriate as BP (designer iteration, simple events) | Explain why migration is not recommended |

## Migration Patterns

### Pattern 1: C++ Base + BP Subclass (Actor)

Most common. Create C++ class with core logic, BP extends for customization.

```cpp
UCLASS(Blueprintable)
class YOURMODULE_API AMyActor : public AActor
{
	GENERATED_BODY()

public:
	AMyActor();

protected:
	virtual void BeginPlay() override;
	virtual void Tick(float DeltaTime) override;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Gameplay")
	float BaseDamage;

	UFUNCTION(BlueprintNativeEvent, Category = "Gameplay")
	void OnActivated();
};
```

**Constructor (required for every class):**

```cpp
AMyActor::AMyActor()
{
	PrimaryActorTick.bCanEverTick = true; // only if BP has Tick enabled

	// Default values from BP Class Defaults
	BaseDamage = 50.0f;
}
```

BP subclass overrides `OnActivated` for specific behavior.

### Pattern 2: C++ Component

Extract logic into a component that BPs can attach.

```cpp
UCLASS(ClassGroup=(Custom), meta=(BlueprintSpawnableComponent))
class YOURMODULE_API UMyComponent : public UActorComponent
{
	GENERATED_BODY()

public:
	UFUNCTION(BlueprintCallable, Category = "MySystem")
	void DoWork();
};
```

### Pattern 3: Function Library

Static utility functions accessible from any BP.

```cpp
UCLASS()
class YOURMODULE_API UMyFunctionLibrary : public UBlueprintFunctionLibrary
{
	GENERATED_BODY()

public:
	UFUNCTION(BlueprintCallable, Category = "Utils")
	static float CalculateValue(float Input);
};
```

### Pattern 4: Widget Blueprint (UUserWidget Subclass)

For migrating Widget Blueprints to C++. Use `BindWidget` to connect C++ to UMG designer widgets.

```cpp
UCLASS()
class YOURMODULE_API UMyWidget : public UUserWidget
{
	GENERATED_BODY()

public:
	UMyWidget(const FObjectInitializer& ObjectInitializer);

protected:
	virtual void NativePreConstruct() override; // design-time preview
	virtual void NativeConstruct() override;    // runtime initialization

	// BindWidget — the UMG designer must have a widget with this exact name
	UPROPERTY(BlueprintReadOnly, meta = (BindWidget))
	TObjectPtr<UTextBlock> TitleText;

	UPROPERTY(BlueprintReadOnly, meta = (BindWidget))
	TObjectPtr<UButton> ConfirmButton;

	// Optional widget — won't crash if missing from designer
	UPROPERTY(BlueprintReadOnly, meta = (BindWidgetOptional))
	TObjectPtr<UImage> IconImage;

	// Animation binding — must match animation name in designer
	UPROPERTY(meta = (BindWidgetAnim), Transient)
	UWidgetAnimation* FadeInAnimation;

	UFUNCTION()
	void HandleConfirmClicked();
};
```

**Source file pattern:**

```cpp
UMyWidget::UMyWidget(const FObjectInitializer& ObjectInitializer)
	: Super(ObjectInitializer)
{
}

void UMyWidget::NativeConstruct()
{
	Super::NativeConstruct();

	if (ConfirmButton)
	{
		ConfirmButton->OnClicked.AddDynamic(this, &UMyWidget::HandleConfirmClicked);
	}
}

void UMyWidget::HandleConfirmClicked()
{
	// Implementation here
}
```

**Key rules for Widget migration:**
- Use `meta = (BindWidget)` for required widgets, `meta = (BindWidgetOptional)` for optional. Only widgets the analysis reports with `is_variable: true` (the `entity_summary` widget entries) get native fields; `widgets` lists the whole tree, and layout-only widgets stay in the Designer.
- Use `meta = (BindWidgetAnim)` with `Transient` for animation bindings
- Choose clear role-based names before generation; rename native BindWidget fields and Designer widgets together using reference-aware Unreal operations. Names must match exactly; Designer widget classes must be assignment-compatible with the native property types. Keep styling/layout/animation authored in BP; expose semantic state through existing presentation hooks. See cortex-bp-migrate: Widget migration ownership and naming.
- Override `NativeConstruct()` for runtime init (replaces BP Construct event)
- Override `NativePreConstruct()` for design-time preview if needed
- Bind delegates in `NativeConstruct()` with null checks
- After migration, reparent the Widget BP to the new C++ class

### Pattern 4a: Widget Blueprint - Advanced Patterns

- Always pair dynamic delegate binding with unbind in `NativeDestruct()`
- Keep `BindWidget` for required controls and `BindWidgetOptional` for optional controls
- Use `BindWidgetAnim` only on transient `UWidgetAnimation*` fields
- Promote frequently observed UI state to `FieldNotify` properties where supported
- For ListView entry widgets, implement `IUserObjectListEntry` and keep entry object binding logic in C++
- Keep named slot content ownership in BP, but expose C++ helpers for slot-safe updates

### Widget Delegate Quick Reference

| Widget Type | Delegate | Notes |
|------------|----------|-------|
| UButton | `OnClicked` | Most common action event |
| UCheckBox | `OnCheckStateChanged` | Bool payload |
| USlider | `OnValueChanged` | Float payload |
| UComboBoxString | `OnSelectionChanged` | Selected option payload |
| UEditableText | `OnTextCommitted` | Commit method aware |
| UEditableTextBox | `OnTextChanged` | Live edit updates |
| USpinBox | `OnValueChanged` | Numeric input |
| UListView | `OnItemClicked` | Item-driven list behavior |

### Widget Migration Decision Override

Keep widget label references and localized format templates in editable Widget Blueprint FText defaults; preserve String Table IDs/keys and format arguments. Native code selects the appropriate label and formats dynamic values. Verify defaults after save/reload against the final native parent rather than copying table paths/keys into constructors.

| Condition | Override Decision |
|----------|-------------------|
| Widget is layout-only with style tweaks | Keep BP |
| Widget has heavy logic in EventGraph | Migrate logic to C++ |
| Widget binds many delegates but little logic | Hybrid (C++ wiring + BP visuals) |
| Widget uses complex animation choreography | Keep animation orchestration in BP |

## Function Classification

| BP Pattern | C++ Specifier | When |
|-----------|--------------|------|
| Function with logic that BP should override | `BlueprintNativeEvent` | Logic benefits from C++, BP needs override point. Generates `_Implementation` virtual. |
| Function only for BP to implement | `BlueprintImplementableEvent` | No C++ body, pure BP override point |
| Final C++ logic, BP calls only | `BlueprintCallable` | BP should not override, just call |

## Common Blueprint Node → C++ Translations

| Blueprint Node | C++ Equivalent | Notes |
|---------------|---------------|-------|
| **Event BeginPlay** | `virtual void BeginPlay() override;` | Call `Super::BeginPlay()` |
| **Event Tick** | `virtual void Tick(float DeltaTime) override;` | Call `Super::Tick()`, set `bCanEverTick` in constructor |
| **Branch** | `if (Condition) { } else { }` | |
| **Sequence** | Statements in order | Emit in pin order (Then 0, Then 1, ...) |
| **ForEachLoop** | `for (auto& Item : Array) { ... }` | |
| **WhileLoop** | `while (Condition) { ... }` | |
| **Gate** | `if (bGateOpen)` with bool state | |
| **DoOnce** | `if (!bHasDone) { bHasDone = true; ... }` | |
| **SwitchOnInt/String/Enum** | `switch (Value) { case ...: }` | Or `if/else if` chains |
| **Get/Set variable** | Direct member access (`MyVariable = Value;`) | |
| **Cast To** | `Cast<ATargetClass>(Actor)` | |
| **Is Valid** | `IsValid(Object)` or `if (Object)` | |
| **Print String** | `UE_LOG(LogYourModule, Log, TEXT("%s"), *Message);` | Or `GEngine->AddOnScreenDebugMessage()` |
| **Spawn Actor** | `GetWorld()->SpawnActor<AMyClass>(SpawnParams);` | |
| **Destroy Actor** | `Destroy();` | |
| **Get/Set Actor Location** | `GetActorLocation()` / `SetActorLocation(NewLocation)` | |
| **Get Player Controller** | `UGameplayStatics::GetPlayerController(this, 0)` | |
| **Create Widget** | `CreateWidget<UMyWidget>(GetOwningPlayer());` | |
| **Add to Viewport** | `Widget->AddToViewport();` | |
| **Delay** | `FTimerHandle` + `GetWorldTimerManager().SetTimer(...)` | Callback-based; chain multiple for sequential delays |
| **Timeline** | `UTimelineComponent*` + `UCurveFloat*`/`UCurveVector*`/`UCurveLinearColor*` | Declare component as UPROPERTY, bind delegates in BeginPlay |
| **Event Dispatcher** | `DECLARE_DYNAMIC_MULTICAST_DELEGATE(...)` + `UPROPERTY(BlueprintAssignable)` | 0-9 param variants available |

## Common Include Paths

| Type | Include Path |
|------|-------------|
| AActor | `GameFramework/Actor.h` |
| APawn | `GameFramework/Pawn.h` |
| ACharacter | `GameFramework/Character.h` |
| APlayerController | `GameFramework/PlayerController.h` |
| UActorComponent | `Components/ActorComponent.h` |
| USceneComponent | `Components/SceneComponent.h` |
| UStaticMeshComponent | `Components/StaticMeshComponent.h` |
| USkeletalMeshComponent | `Components/SkeletalMeshComponent.h` |
| UCapsuleComponent | `Components/CapsuleComponent.h` |
| UBoxComponent | `Components/BoxComponent.h` |
| USphereComponent | `Components/SphereComponent.h` |
| UUserWidget | `Blueprint/UserWidget.h` |
| UTextBlock | `Components/TextBlock.h` |
| UButton | `Components/Button.h` |
| UImage | `Components/Image.h` |
| UProgressBar | `Components/ProgressBar.h` |
| UWidgetAnimation | `Animation/WidgetAnimation.h` |
| UBlueprintFunctionLibrary | `Kismet/BlueprintFunctionLibrary.h` |
| UGameplayStatics | `Kismet/GameplayStatics.h` |
| UKismetMathLibrary | `Kismet/KismetMathLibrary.h` |
| FTimerHandle | `TimerManager.h` |

## Blueprint Cleanup Tools

### Guarded native member adoption

Hand-over of Blueprint state to a native parent is done by guarded commands, not by deleting variables. **Never use `cleanup_migration` or `remove_variable` to move a variable into C++**: removing the variable destroys every get/set node that names it. `adopt_native_member` retargets those nodes to the native property, carries the default, placed-instance values and child CDOs, and reads the result back fail-closed.

**Record the Blueprint default before the native build.** When a native parent gains a property with the same name and type, the next Blueprint load/compile conforms the variable away, and the Blueprint's saved default is not carried over (the native default is observed). A later `adopt_native_member` reports `engine_already_adopted` and cannot recover the old value. Capture it first with `export_snapshot` or `get_class_defaults`, then pass it as `mappings[].default`; otherwise acknowledge `default_unverified:<variable>` to keep the native value.

All of the commands below are routed through `blueprint_cmd`, are strict (unknown params are refused), take `dry_run`, an optional `expected_fingerprint` (copy it from a `dry_run`; a stale one refuses `STALE_PRECONDITION`) and an explicit `compile` / `save`. Run every one with `dry_run: true` first and read `required_acknowledgment`, `collisions`, `referencing_nodes` and `save_game_findings` before applying.

**Workflow (variables):**

```
1. export_snapshot (before)                         -> out_path under Saved/
2. reparent dry_run: true                           -> collisions, required_acknowledgment, cdo_delta, fingerprint
3. Acknowledge: acknowledged_collisions = exactly the dry run's required_acknowledgment keys
4. reparent (save: false)                           -> readback matched, compile clean
5. adopt_native_member dry_run: true, then apply     -> state, type match, nodes, instances, redirect line
6. compile                                          -> blueprint_cmd(command="compile")
7. export_snapshot (after) + compare_snapshots      -> the member is `moved`, never `removed`
8. level.export_class_instances                     -> placed-instance values read from the map on disk
```

```python
blueprint_cmd(command="reparent", params={
    "asset_path": "/Game/Blueprints/BP_Electrobox",
    "new_parent": "/Script/MyGame.AElectroboxBase",   # full path, Blueprint path, or a UNIQUE short name
    "dry_run": True,
})
# then, with the keys the dry run returned:
blueprint_cmd(command="reparent", params={
    "asset_path": "/Game/Blueprints/BP_Electrobox",
    "new_parent": "/Script/MyGame.AElectroboxBase",
    "expected_fingerprint": fingerprint_from_dry_run,
    "acknowledged_collisions": required_acknowledgment,
    "save": False,
})
blueprint_cmd(command="adopt_native_member", params={
    "asset_path": "/Game/Blueprints/BP_Electrobox",
    "mappings": [{"bp_variable": "bPowerOn", "native_property": "bPowerOn"}],
    "dry_run": True,
})
```

**Parameters (exact):**

| Command | Required | Optional |
|---------|----------|----------|
| `reparent` | `asset_path`, `new_parent` | `dry_run`, `expected_fingerprint`, `compile` (default true), `save` (false; requires compile), `acknowledged_collisions`, `report_path` (full CDO delta file under Saved/Content/Config; the inline list is omitted), `resync_embedded` (false; Widget Blueprints: copy the new default into embedded templates that still hold the old one) |
| `rename_member` | `asset_path`, `kind` (`variable`/`function`/`dispatcher`/`local`), `old`, `new` | `function` (owner graph, required for `local`), `dry_run`, `expected_fingerprint`, `compile` (true), `save` (false), `persist_embedded` (false), `acknowledged_losses` |
| `adopt_native_member` | `asset_path`, `mappings` (`[{bp_variable, native_property, default?}]`; `default` only for `engine_already_adopted`) | `transfer_default` (true), `retarget_nodes` (true; false is refused for renames), `dry_run`, `expected_fingerprint`, `compile` (true; required for `save`, `transfer_default=false`, renames), `save` (false), `acknowledged_losses` |
| `adopt_scs_into_native` | `asset_path`, `mappings` (`[{scs_node, native_component}]`) | `copy` (any of `transform`, `properties`, `attach`; default all), `remove_scs` (false; required when the SCS node has the inherited component's name), `dry_run`, `expected_fingerprint`, `compile` (true), `save` (false), `acknowledged_losses` |
| `swap_scs_component_class` | `asset_path`, `component_name`, `new_class` | `dry_run`, `expected_fingerprint`, `compile` (true), `save` (false), `acknowledged_losses` |
| `remove_variable` | `asset_path`, `name` | `dry_run`, `expected_fingerprint`, `compile` (false), `save` (false), `remove_referencing_nodes` (false), `acknowledged_losses` |
| `change_variable_type` | `asset_path`, `variable`, `type` | `dry_run`, `expected_fingerprint`, `compile` (true), `save` (false), `acknowledged_losses` |
| `clear_recovery_block` | `asset_path` | `dry_run` (false; verifies `would_clear`, clears nothing) |

**Dirty packages after adoption.** An `adopt_native_member` apply publishes `dirty_packages`: package names that became dirty during the run, excluding packages already dirty. The compile and placed-actor reinstancing can dirty map and instance packages even when every carried value was unchanged (`cdo_delta` empty). Treat the list as the complete set to save or discard deliberately; never assume only the Blueprint package changed.

**Reparent recovery and embedded widget templates.** A failed `reparent` restores the Blueprint including its generated-class CDO values (`rollback_cdo_restored`) and lists `reload_packages` (`[{package, file, was_dirty_before}]`) with a `reload_instruction`: other loaded packages the failed run marked dirty. Reload them from disk before saving anything (`was_dirty_before: true` means the reload also discards earlier unsaved edits). The reparent plan reports `type_changing_call_sites` / `type_changing_call_site_count` (nodes that call through a variable or binding whose type becomes a base class under the new parent; `resolves_on_new_type: false` means the compile would break that link) as a non-blocking `warnings` entry. For a Widget Blueprint, `reparent` and `set_class_defaults` report `embedded_instances` (other loaded Widget Blueprints whose embedded templates still hold the old default) and a `reparent` apply reports `dropped_overrides` (instance overrides whose property no longer exists on the class); `resync_embedded: true` copies the new default into exactly the stale templates, never over an intentional override. When any template stays stale (or was captured before the mutation and no longer resolves), the response adds `embedded_stale_owners` (`[{asset_path, widget_names, null_widget_names}]`) and an `embedded_instruction` (also in `warnings`): do not compile, save, or runtime-check those owners until they are resynced or a fresh Editor process discards the in-memory state; a null template cannot be repaired by a resync. `adopt_native_member` also plans `engine_already_adopted` for a same-named native property that is not Blueprint visible once the Blueprint variable no longer exists; while the variable still exists the "not Blueprint visible" refusal remains.

**Acknowledgement rules.** `POTENTIAL_DATA_LOSS` returns `required_acknowledgment`; apply only with the exact same set. `reparent` takes `variable:<n>`, `scs:<n>` and `save_game:<n>` in `acknowledged_collisions`; every other command takes its keys in `acknowledged_losses`. A `SaveGame` variable that is removed or moved is a finding unless the native property keeps the exact name and exact type and carries `SaveGame` itself: acknowledge `save_game:<variable>` only after confirming existing save files do not matter.

**Renames need a redirect for placed instances.** `adopt_native_member` with `bp_variable != native_property` refuses `MISSING_PROPERTY_REDIRECT` and returns the exact `[CoreRedirects]` line (property redirect). Add it to `Config/DefaultEngine.ini` yourself (the command never edits ini files), restart or reload so the redirect is active, then re-run. Acknowledging `instance_values:<variable>` instead accepts that unloaded placed instances lose the value. `rename_member` refuses while another Blueprint (including derived classes and Level Blueprints) references the member in its graph; graph references are never rewritten. On a Widget Blueprint it reports `embedded_instance_overrides` for loaded embedded templates that override the old variable name, with `embedded_stale_owners` and an `embedded_instruction`; pass `persist_embedded: true` (requires `compile: true`) to mark those outer Blueprints modified, and `save: true` to save them, so the override is written under the new name.

**SCS route: native vs ICH.** `adopt_scs_into_native` picks the route from the target and reports it as `route`. A component declared by the native parent is a default subobject of the generated-class CDO (`native_cdo`); a component of a parent Blueprint's SCS is overridden through the `InheritableComponentHandler` (`ich`). Compile the Blueprint against the native parent first (`STALE_PRECONDITION` otherwise; a Blueprint in error is accepted only when every error is the duplicate-name collision of a mapped node). Acknowledge `child_override:<blueprint>`, `property:<name>` and instanced sub-object keys from the dry run. `swap_scs_component_class` keeps the node identity and refuses (`INVALID_OPERATION`) when child Blueprints override the node through an ICH record.

**Error codes:** `AMBIGUOUS_CLASS` (short class name matches several classes; the refusal lists the candidates, pass the full path), `INVALID_PARENT_CLASS` (family change), `NAME_COLLISION` (blocking collision; for `reparent` with SCS collisions use `compile: false` then `adopt_scs_into_native`), `POTENTIAL_DATA_LOSS`, `MEMBER_REFERENCED` (get/set nodes would be destroyed; use `adopt_native_member` or `remove_referencing_nodes: true`), `MISSING_PROPERTY_REDIRECT`, `READBACK_MISMATCH` (the Blueprint was restored), `STALE_PRECONDITION`, `INVALID_FIELD`, `INVALID_OPERATION`.

**Outcome fields (every guarded command):** `apply_status` (`dry_run` / `applied` / `failed`), `compile_status` (`skipped` when no compile ran), `readback_status` (`matched` / `mismatched` / `skipped`), `rollback_status` (`not_needed` / `restored` / `unverified`; `unverified` also sets `blocked` and stops further mutation), `save_status` (`skipped` / `saved` / `failed`), `error_count`, `warning_count`, `diagnostics`, `fingerprint_before`, `fingerprint_after`. Treat only `readback_status: matched` as success; `reparent` reports `reparented: true` only after readback.

A `blocked` result also carries `in_memory_state` (`pre_call_state_restored`, `content_restored_compiled_state_unverified`, `in_memory_state_unverified`), `block_clearable_without_reload`, `block_reason` and `next_actions`. When the recorded failed checks are only `generated_state`/`recovery_compile`, `blueprint_cmd(command="clear_recovery_block", params={"asset_path": ...})` re-verifies the pre-call snapshot, migration fingerprint and graph authoring hash and clears the block without a reload (`dry_run` first reports `would_clear`); it refuses `STALE_PRECONDITION` when the asset was edited and `INVALID_OPERATION` when a content or operation-owned check failed. Only `core_cmd` `reload_asset` clears those content-failed blocks.

### cleanup_migration

Guarded parent-class cleanup for the pipeline's bulk step: reparents (with the same preflight as `reparent`), removes migrated function graphs and removes variables that the migration did not hand to a native member. A variable that a native member replaces is adopted by the engine and reported in `adopted_by_engine` with `cdo_readback` (`{member: {before, after, preserved}}`); a mismatch fails closed with `READBACK_MISMATCH`. For variables that must keep their nodes, use `adopt_native_member` above. Run it on the original Blueprint, in place.

```python
blueprint_cmd(command="cleanup_migration", params={
    "asset_path": "/Game/Blueprints/BP_Enemy",
    "new_parent_class": "/Script/MyGame.AEnemyBase",
    "remove_functions": ["CalculateDamage", "OnHit"],
    "dry_run": True,
})
```

**Parameters:**
- `asset_path`: Blueprint asset path (required)
- `new_parent_class`: Blueprint path, full class path or unique short name. Optional — omit to skip reparenting.
- `remove_variables`: Variables to remove (removed by the pre-captured variable GUID). A variable that is still referenced by get/set nodes refuses `MEMBER_REFERENCED` unless `remove_referencing_nodes` is true.
- `remove_functions`: Function graph names to remove. Optional.
- `dry_run`: Report the plan, referencing nodes and SaveGame findings; mutates nothing.
- `expected_fingerprint`: Stale-write guard from a dry run.
- `remove_referencing_nodes` (default `false`): Remove the graph nodes that name an explicitly removed variable.
- `acknowledged_collisions`: Exactly the reparent plan's `required_acknowledgment` keys (`variable:<n>`, `scs:<n>`).
- `acknowledged_losses`: Exactly the SaveGame keys (`save_game:<variable>`).
- `expected_cdo_values`: The stage's `cdo_expectations`, passed back on the finalize-only call; a difference fails closed.
- `compile` (default `true`): Compile after cleanup with the editor's reparent flags (the new native parent's defaults win).
- `save` (default `true`): Writes the whole package, including earlier staged edits. The migration pipeline passes `false` so `core_cmd` `reload_asset` can still discard the migration; compile errors prevent saving either way.

**Reparent type safety:** Only same-family reparenting is allowed (Actor → Actor subclass, ActorComponent → ActorComponent subclass, UserWidget → UserWidget subclass); a cross-family reparent returns `INVALID_PARENT_CLASS`. Blocking collisions return `NAME_COLLISION`; unacknowledged collisions or SaveGame losses return `POTENTIAL_DATA_LOSS` with `required_acknowledgment`.

**Error cases:**
- `BlueprintNotFound`: Asset path not found
- `INVALID_FIELD`: Missing `asset_path` or parent class not found
- `AMBIGUOUS_CLASS`, `INVALID_PARENT_CLASS`, `NAME_COLLISION`, `POTENTIAL_DATA_LOSS`, `MEMBER_REFERENCED`, `READBACK_MISMATCH`: see the guarded commands above
- `SaveFailed`: Package could not be saved to disk

### Interface and user-type replacement (CortexSandbox#122)

Moving a Blueprint Interface (BPI) to a native `UINTERFACE`, or a user-defined struct/enum (UDS/UDE) to a native type, is done by guarded commands, never by hand-editing graphs. Exact parameters, result fields and error codes: `resources/mcp-tool-reference.md` ("Interface and type inventories", "Interface migration", "Interface migration ops", "User-defined struct/enum replacement").

**Migration-order caveat (read first).** The implementers and the callers of one BPI are migrated in **one reviewed wave**. A retargeted caller sends the native interface message, which cannot reach an implementer that still implements only the BPI; and `replace_interface` refuses an implementer that still has an in-asset caller of the old interface. So: inventory every implementer **and** every caller first, preview **all** of them, review the previews together, then apply them all in the same editor session in the order below. Never apply half a wave and ship, and never treat one asset's success as proof the wave works.

**Interface wave:**

```
1. reflect_cmd find_interface_implementers   interface = the BPI, path_prefixes, out_path under Saved/
                                             -> implementers (direct and inherited), callers
                                                (message | typed_call | interface_cast), unresolved_callers,
                                                referencers {implements, calls_or_messages, other} (every hard referencer
                                                of the BPI, classified; `other` = e.g. a variable typed by the BPI);
                                                optional `implementer` narrows to one asset (implementer_handles)
2. Resolve unresolved_callers by hand; list derived Blueprints that override a mapped function (the replace_interface
   preview refuses them) and handle them in the same wave
3. Decide per old function: `to` (default same name) and the pin_map (stale pin -> replacement pin, entry input|output)
4. PREVIEW EVERYTHING, apply nothing:
     - every implementer: blueprint_cmd replace_interface dry_run=true
     - every caller asset: graph_cmd apply_patch migration retarget_calls (no `sites`)
   Review sites[], blocked reasons, functions/dropped_stubs/new_stubs, preservation[] and every validation_hash
5. APPLY per asset, one call each, from the preview's own keys:
     a. caller assets (and implementers with in-asset callers): retarget_calls with `sites` = the exact preview echo
        and expected_fingerprint / expected_validation_hash from that preview
     b. implementers: replace_interface dry_run=false with expected_validation_hash (the preview's validation_hash;
        expected_fingerprint = fingerprint_before is optional and checked when supplied)
   A refused echo, stale hash or READBACK_MISMATCH means: re-run that asset's preview and re-review; nothing was changed
6. blueprint_cmd compile_all path_prefix = the wave's folders                 -> no new errors
7. Prove it:
     reflect_cmd find_interface_implementers (old BPI)  -> implementer_count 0, caller_count 0, unresolved_callers empty,
                                                           referencers.implements and .calls_or_messages empty
     reflect_cmd find_interface_implementers (new interface) -> every expected implementer and caller
8. Save explicitly (save:true on each apply, or blueprint_cmd save after inspection), then `reflect_cmd(command="get_referencers", params={"asset_path": <old BPI>})`;
   delete it (core.delete_asset) only when nothing references it
```

```python
# 4. previews
blueprint_cmd(command="replace_interface", params={
    "asset_path": "/Game/Blueprints/BP_Applier",
    "old_interface": "/Game/Interfaces/BPI_StressApplier",
    "new_interface": "/Script/MyGame.StressApplierInterface",
    "function_map": [{"from": "ApplyStress", "to": "ApplyStress",
                      "pin_map": [{"entry": "input", "from_pin": "Amount", "to_pin": "Amount"}]}],
    "dry_run": True,
})
graph_cmd(command="apply_patch", params={
    "asset_path": "/Game/UI/WBP_Popup",
    "patch_id": "<uuid>", "expected_fingerprint": fingerprint, "dry_run": True,
    "migration": {"op": "retarget_calls",
                  "from": {"owner": "/Game/Interfaces/BPI_StressApplier", "function": "ApplyStress"},
                  "to": {"owner": "/Script/MyGame.StressApplierInterface", "function": "ApplyStress"},
                  "pin_map": [{"from_pin": "Amount", "to_pin": "Amount"}]},
})
# 5a. apply: the same request plus the exact `sites` of the preview and expected_validation_hash
graph_cmd(command="apply_patch", params={ ...same..., "dry_run": False,
    "expected_validation_hash": validation_hash, "migration": {..., "sites": preview_sites}})
```

Rules that follow from the contracts: the apply of `retarget_calls` is single-asset with its own exact echo (the wave is a loop of per-asset calls, there is no multi-asset transaction); it has **no replay** (after a success the sites are gone and a repeat is refused, so re-preview instead); `replace_interface` is idempotent for an identical request. Every failed apply restores the asset (journal, exactly one recovery compile); `rollback_status: unverified` blocks the asset and requires manual inspection. `mode` is `message` when `to.owner` is an interface and `call` when it is a class; a message that becomes a direct call is `blocked: target_incompatible` unless its target pin connects directly. Nothing is saved unless `save:true`.

**Removing a BPI without a replacement.** `blueprint_cmd remove_interface` requires `preserve_implementations` and a `dry_run` first; apply with the dry run's `validation_hash` as `expected_validation_hash` (`expected_fingerprint` is optional). `true` keeps interface graphs as ordinary functions and turns events into custom events (the dry run's `in_asset_callers` shows callers that will now dangle); `false` deletes the graphs and removes each interface event together with its island (the exec chain it drives plus the pure nodes that only feed it). The dry run lists `removed_node_guids` and `retained_node_guids` (`reason`: `shared`, `collapsed_graph`, `macro_instance`, `timeline`, `component_template`), exactly what apply deletes and keeps; a retained node stays in the graph and nothing behind it is deleted, so review it. Dropping an implementation is still an explicit loss; one editor undo restores the removed nodes and links.

**User struct / enum wave:**

```
1. reflect_cmd find_type_usages (user type)           -> inventory by category; load_failures / skipped_assets are NOT "free"
2. data_cmd plan_type_replacement  user_type, native_type, member_map / value_map, baseline_dir
                                                      -> exact [CoreRedirects] lines + plan file; every refusal listed in details.problems
3. Operator: paste the lines into Config/DefaultEngine.ini under [CoreRedirects]; RESTART the editor
   (Cortex never edits an ini or restarts; a redirect added after assets loaded is not active)
4. data_cmd verify_type_replacement  plan_path, save:false     -> REDIRECTS_NOT_ACTIVE (+ lines, instruction) until active;
                                                                 then converted / compiled / baseline diff / still_referenced
5. Fix differences, then verify_type_replacement save:true     -> DIRTY_EDITOR_STATE when an affected package has unsaved changes
6. reflect_cmd find_type_usages (native type)         -> proves no residual use of the user type
7. core.delete_asset the user type only when still_referenced is empty, then remove the redirect lines
```

Redirect placement: `ObjectRedirects` with `OverrideClassName` is what redirects a UDS import (`StructRedirects` alone does not), and `PropertyRedirects` carry the GUID-suffixed member names; paste every emitted line, unmodified. `plan_type_replacement` refuses while a redirect for the user type is already registered (`redirect_present`), so re-plan only after removing the lines; once they are active, run `verify_type_replacement`.

## StateTree Task and AnimBP Binding Migration (CortexSandbox#125)

Ripper scale that shaped this sequence: 31 StateTree task/condition Blueprints (`ST_TutorialMain` alone binds 72 properties through their instance-object properties) and 21 Animation Blueprints (`ABP_Patient`: 340 nodes, 3 state machines, 13 states, thread-safe update, property-access nodes, `AnimNotify_*` handlers). Exact parameters and results: `resources/mcp-tool-reference.md` ("StateTree", "Animation", "Graph"); the StateTree procedure is in `resources/statetree-development.md` ("Node Migration Pipeline").

**Boundary.** These commands move *data, bindings and references*; they never port logic. The native task/condition/evaluator, the native `UAnimInstance` member or function, and every native `AnimNotify_*` handler must be written in C++ first (and the editor restarted or built) before the matching command can target it. Do not claim logic parity from a successful replacement.

### StateTree: 31 task/condition Blueprints

1. **Inventory.** `statetree_cmd list_assets`; for every tree `get_node_bindings` (page all nodes, `limit` 200) and record `whole_tree_binding_count` plus each node's `node_type.class_path`. Group nodes by Blueprint class; one class is one migration unit (`blueprint_class` replaces every node of it in one transaction and one compile).
2. **Order the units.** Start with classes with the fewest bindings and only resolved ones (`resolved:true`); defer classes whose properties feed other nodes (their outputs are sources of other bindings) and condition classes (a native condition fixture can only bind from tree parameters or an evaluator). Never start a unit that has an unresolved binding: fix or report it first (`replace_node` refuses it as `VERIFICATION_FAILED`, and validation or compile would delete it).
3. **Native type.** Mirror the Blueprint's instance properties by name and type (`reflect_cmd class_detail` on the Blueprint class) in a native `FStateTree*Base` struct with an instance-data struct, or a native `UStateTree*BlueprintBase` subclass when the wrapper must stay; implement the logic from the Blueprint graph (`graph_cmd get_subgraph` / `trace_exec`). Properties renamed in C++ go in `property_map`.
4. **Dry run, then apply.** `replace_node` `dry_run:true` for the class; resolve `POTENTIAL_DATA_LOSS` only with the user's acknowledgment; apply with `compile:true`; require `bindings.after_count == before_count`, `compile_status:"success"`.
5. **Verify.** `compile` again, `get_node_bindings` for the nodes (counts equal, `property_guid` null), PIE + `get_runtime_state` + `LogStateTree` check. Save only after that.
6. **Retire.** When `get_node_bindings` shows no node of the Blueprint class and `reflect_cmd(command="get_referencers", params={...})` is clean, the Blueprint class can be removed through the normal asset workflow. Repeat per unit, one tree and one unit at a time; engines below UE 5.8 cannot run this sequence (`NOT_AVAILABLE`).

### AnimBP: 21 Animation Blueprints

1. **Read.** `graph_cmd list_graphs include_subgraphs:true` (every state/transition/conduit graph has a `graph_guid`; address repeated names such as `Transition` by `graph_path`), then `anim_cmd get_animbp_info` with `include:["bindings","node_functions","property_access","lifecycle","notify_handlers"]`. Treat `unsupported_binding_nodes` and a `truncated` marker as unfinished analysis, not as zero.
2. **Plan the native base.** From `bindings`/`property_access` (`root_declared_in:"blueprint"`) list the Blueprint variables the graph reads; from `node_functions` the functions bound to slots or function bindings; from `lifecycle` the update hooks, their `native_equivalent` and the `non_thread_safe_calls` a `NativeThreadSafeUpdateAnimation` port must avoid or isolate; from `notify_handlers` the `AnimNotify_*` events, whether `native_signature_compatible`, and which would `conflict` with a native handler.
3. **Reparent.** Build the native `UAnimInstance` subclass, then `blueprint_cmd reparent` dry run and apply (see "Guarded native member adoption").
4. **Variables.** `blueprint_cmd adopt_native_member` dry run then apply: it retargets K2 get/set nodes, anim-node pin bindings and property-access nodes while the old variable still exists and consumes the variable. A variable removal on its own goes through `remove_variable`, which refuses `MEMBER_REFERENCED` while an anim binding still names it. Proof: `get_animbp_info` again, same binding count, `root_declared_in:"native"`.
5. **Functions.** `anim_cmd rebind_function` dry run then apply (rebind while the old function exists), then retire the old function with the guarded `blueprint_cmd remove_graph` (`dry_run:true` preview first, then apply with the preview's validation hash; not `remove_variable`, which handles variables only). K2 call nodes to the old function are not touched; they are listed in `unmodified_references` and are changed through guarded `graph_cmd` authoring.
6. **Notify handlers (mapping and readiness only).** `notify_handlers` tells you which `AnimNotify_<Name>` Blueprint events exist and whether a native handler of that name (`native_declares`, `native_signature_compatible`) would collide (`conflict`): adding the native function makes the Blueprint fail to compile on the editor-created event. **Guarded removal of an ordinary editor-created `AnimNotify_*` event entry is currently unavailable:** `retire_entries` refuses an event that is not an inherited unbound override, and `prune_island` removes only the owned island and keeps the entry node itself. Do not add the native handler to a shipped AnimBP expecting to retire the entry through Cortex; leave the Blueprint handler as the owner (or remove the event by hand in the editor, outside Cortex) and record the limitation. Tracked by the open request `docs/requests/graph/2026-11-05-graph-policy-driven-reviewed-removal-node-families.md` (policy-driven reviewed removal for node families).
7. **Update logic.** Port `BlueprintThreadSafeUpdateAnimation`/`BlueprintUpdateAnimation` bodies manually using the lifecycle report; the commands do not port logic. Compare `get_animbp_info` before and after and play in PIE.

## SCS Component Migration

When migrating Blueprint SCS components (Components panel) to C++ `CreateDefaultSubobject` declarations, first inspect `analyze_for_migration.scs_collisions`. Adoptable collisions can be resolved by setting the inherited C++ property default to the owned SCS template with `set_class_defaults` using the recommended qualified value such as `OpenSeq@self`. Blocking collisions should be renamed with `rename_scs_component` before reparenting or cleanup.

After the C++ class is created and the Blueprint is reparented, remove redundant SCS entries with `remove_scs_component`.

### Workflow: Migrate a Blueprint Component to C++

```
1. Run analyze_for_migration and inspect scs_collisions
2. For adoptable collisions, run set_class_defaults with recommended_params (often Name@self) and "save": true (without it the change stays in memory only)
3. For blocking collisions, run rename_scs_component with the recommended new_name
4. Generate C++ class with CreateDefaultSubobject in constructor
5. Build project
6. `reparent` (`dry_run` first, `compile: false` when SCS collisions remain) — reparent the Blueprint to the new C++ class; then `adopt_scs_into_native` for each SCS node the C++ class now declares (see "Guarded native member adoption")
7. `remove_scs_component` — delete a now-redundant SCS node that was not handed over (`adopt_scs_into_native` with `remove_scs: true` already removes the adopted one)
8. `blueprint_cmd(command="compile", params={"asset_path": "..."})` — verify clean compile
```

**Example:**

```python
# After C++ class is built and Blueprint is reparented:
remove_scs_component(
    asset_path="/Game/Blueprints/BP_JumpPad",
    component_name="StaticMeshComponent0",
    compile=True
)
# Returns: {"removed_component": "StaticMeshComponent0", "compiled": true, "compile_status": "UpToDate"}
```

**Parameters:**
- `asset_path`: Blueprint asset path
- `component_name`: Variable name shown in the Components panel (matches the SCS node's variable name)
- `compile` (default `true`): Compile after removal
- `acknowledged_losses`: Echo the exact `required_acknowledgment` array after a
  `POTENTIAL_DATA_LOSS` refusal and explicit user confirmation.
- `force`: Explicit override for dirty instanced sub-object loss; avoid unless requested.

**Error cases:**
- `ComponentNotFound`: The component name was not found in the SCS — check the exact variable name via `blueprint_cmd` `get_info`
- `InvalidField` (code): Blueprint has no SCS — only Actor-based Blueprints have SCS; component and widget Blueprints do not
- `POTENTIAL_DATA_LOSS`: Dirty instanced sub-object state would be lost. Surface the
  `dirty_details` and `required_acknowledgment` to the user before retrying.
- `COMPILE_FAILED`: The post-removal compile failed; the command rolls back and does not save.

**Child component handling:** If the removed component has children in the hierarchy, they are automatically re-parented to the removed node's parent. No manual child re-wiring is needed.

## Backup, Save, and Recompile

These commands support the FINALIZE and COMPLETE phases of the migration pipeline. The Blueprint is migrated **in place**: it is never renamed, moved, or replaced by a copy.

### Why the original is never renamed

`IAssetTools::RenameAssets` runs `FAssetRenameManager::FixReferencesAndRename` (Engine/Source/Developer/AssetTools/Private/AssetRenameManager.cpp), which loads and rewrites every referencer to the renamed asset's path. Renaming `BP_Enemy` to `BP_Enemy_Backup` therefore moves every referencer onto the backup, and renaming a migrated copy to `BP_Enemy` afterwards does not move them back. Reparent the original in place instead.

### duplicate (backup snapshot)

Creates `BP_Name_Backup` before the first mutation. A duplicate has no referencers; it is a read-only snapshot for comparison, not a restore source. `duplicate` only marks the package dirty, so save it right away (`blueprint_cmd(command="save", params={"asset_path": "/Game/Blueprints/BP_Enemy_Backup"})`) and verify with `core_cmd(command="asset_fingerprint", params={"paths": ["/Game/Blueprints/BP_Enemy_Backup"]})` (non-empty `package_saved_hash`, `is_dirty: false`); the PREPARE editor restart discards unsaved assets.

Placed level instances reference the original, not the backup, so when `reflect_cmd(command="get_referencers", params={...})` shows level placements also export their per-instance overrides before the first mutation: `level_cmd(command="export_class_instances", params={"class": "/Game/Blueprints/BP_Enemy", "maps": ["/Game/Maps/Main"], "out_path": "<project>/Saved/Migration/BP_Enemy_placed_instances_baseline.json"})`. The verifier runs the same export afterwards and diffs the two reports.

```python
blueprint_cmd(command="duplicate", params={
    "asset_path": "/Game/Blueprints/BP_Enemy",
    "new_name": "BP_Enemy_Backup",
    "new_path": "/Game/Blueprints",
})
```

**Parameters:** `asset_path` (source), `new_name`, `new_path` — all required.

### save

Writes the Blueprint package. Used twice in the pipeline: on the backup right after `duplicate`, and on the migrated Blueprint once, after the final clean compile (earlier `remove_scs_component` / `rename_scs_component` calls may already have written that package).

```python
blueprint_cmd(command="save", params={"asset_path": "/Game/Blueprints/BP_Enemy"})
```

Commands that always write the package without a `save` option: `rename_scs_component`, `remove_scs_component`.

### recompile_dependents

Recompiles all Blueprints that depend on the given Blueprint. Call after the Blueprint is saved to clear stale data caused by the class-layout change.

```python
blueprint_cmd(command="recompile_dependents", params={
    "asset_path": "/Game/Blueprints/BP_Enemy"
})
# Returns:
# {
#   "asset_path": "/Game/Blueprints/BP_Enemy",
#   "dependent_count": 3,
#   "recompiled_count": 3,
#   "results": [
#     {"blueprint": "/Game/Blueprints/BP_EnemyBoss", "status": "success", "errors": []},
#     {"blueprint": "/Game/Blueprints/BP_EnemyMinion", "status": "success", "errors": []},
#     ...
#   ],
#   "dirty_packages": ["/Game/Blueprints/BP_EnemyBoss", "/Game/Blueprints/BP_EnemyMinion"]
# }
```

**Parameters:**
- `asset_path`: The Blueprint whose dependents should be recompiled

**Result fields per dependent:**
- `blueprint`: Full object path of the dependent
- `status`: `"success"` or `"error"`
- `errors`: Array of error strings (empty on success)

**Error cases:** `BlueprintNotFound` if `asset_path` does not exist.

**Side effect:** the command recompiles dependents but does not save them, so each recompiled dependent is left dirty in the editor. `dirty_packages` lists the packages that became dirty during this run (packages already dirty are excluded; the failure details carry the same field). Report them and either save each explicitly (`blueprint_cmd` `save`) with the user's agreement or state that a later Save All will include them.

### rename (archiving the backup only)

Only the backup snapshot may be renamed or moved, because it has no referencers. Use this to archive it:

```python
blueprint_cmd(command="rename", params={
    "source_path": "/Game/Blueprints/BP_Enemy_Backup",
    "dest_path": "/Game/Migration/Backups/BP_Enemy_Backup",  # keep the recorded backup_path leaf (e.g. BP_Enemy_Backup2 after a collision)
})
```

`rename` leaves one redirector at the source path. It has no referencers and is harmless; leave it. Do not run `fixup_redirectors` as part of a migration: it is folder-wide and recursive by default, force-deletes unreferenced redirectors, and refuses referenced redirectors before mutation (Unreal's fixup opens its interactive report dialog), which can touch unrelated assets; use `dry_run: true` on `core.fixup_redirectors` to inspect classification and referencer packages without changing anything. If cleanup is wanted, list first with `core_cmd(command="list_redirectors", params={"path": "/Game/Blueprints", "recursive": false})`, show the result to the user, and fix up only that single redirector path after explicit confirmation. Never use `rename` on the migrated Blueprint.

### compare_blueprints

Structurally compares two Blueprints and returns a list of differences. Used in the VERIFY phase to compare the read-only backup snapshot against the in-place migrated Blueprint. The differences must be exactly the migrated members. Run it only after the migrated Blueprint compiles clean (known crash vector on recently reparented Blueprints with stale references, Issue 99); verification must not depend on it.

```python
blueprint_cmd(command="compare_blueprints", params={
    "source_path": "/Game/Blueprints/BP_Enemy_Backup",
    "target_path": "/Game/Blueprints/BP_Enemy"
})
# Returns:
# {
#   "match": true,
#   "source_path": "...",
#   "target_path": "...",
#   "differences": [],
#   "summary": {"total_checks": 12, "matches": 12, "differences": 0}
# }
```

**Parameters:**
- `source_path`: Baseline Blueprint (the pre-migration backup snapshot)
- `target_path`: Blueprint to compare against the baseline
- `sections` (optional): Array to restrict comparison — valid values: `"variables"`, `"functions"`, `"components"`, `"cdo"`

**Sections compared by default (all four):**
- `variables` — variable names, types, and default values
- `functions` — function graph presence on each side
- `components` — SCS component names and classes
- `cdo` — CDO property values for all Blueprint-visible properties

**Difference entry fields:**
- `section`: Which section the difference is in
- `item`: Variable/function/component/property name
- `message`: Human-readable description
- `source_value`: Value from source Blueprint
- `target_value`: Value from target Blueprint

**Example with sections filter:**
```python
blueprint_cmd(command="compare_blueprints", params={
    "source_path": "/Game/Blueprints/BP_Enemy_Backup",
    "target_path": "/Game/Blueprints/BP_Enemy",
    "sections": ["variables", "components"]
})
```

**Error cases:** `BlueprintNotFound` if either path does not exist; `InvalidField` if params are missing.

## BP Audit Patterns

When analyzing a Blueprint against existing C++ code, check for:

- **Duplication:** BP reimplements logic already in a C++ parent or sibling class
- **No-op overrides:** BP overrides a C++ function with identical or trivial logic (just calls Super)
- **Dead code:** Nodes with no execution path leading to them, disconnected subgraphs
- **Variable shadowing:** BP variable with same name as a parent C++ variable
- **Orphaned BP:** No other assets reference this Blueprint (check with `search_assets`)

## Known Limitations

| Limitation | Impact | Workaround |
|-----------|--------|------------|
| Complex graph flow | May produce approximate translations | Flag for user review |
| Latent action chains (3+) | Sequential delays/MoveTo require state machine pattern | Agent generates state enum + switch for 3+ latent chains |
| Blueprint-only parent chain | Cannot reparent to C++ if parent is also a Blueprint | Migrate parent first, then children |

## UE Coding Standards for Migration

- `UPROPERTY` for all Blueprint-visible variables with `Category`
- `UFUNCTION(BlueprintCallable)` for functions BPs can call
- `UFUNCTION(BlueprintNativeEvent)` for functions BPs can override (generates `_Implementation`)
- `UFUNCTION(BlueprintImplementableEvent)` for pure BP override points (no C++ body)
- `GENERATED_BODY()` in every UCLASS
- `YOURMODULE_API` export macro on all classes
- Constructor with default values from BP Class Defaults
- No `LogTemp` — use project log category
- PascalCase naming, Allman braces, tabs for indentation
- Forward declare in .h where possible, full includes in .cpp only
- `#pragma once` header guard
- Correct parent class from BP analysis (never hardcode AActor)

## Deprecated API Patterns

Cross-reference these against Blueprint analysis results during migration. Flag matches in the preview before generating C++ code. Use the modern replacement API in all generated code.

| Pattern | Deprecated Since | Replacement | Detection Signal |
|---------|-----------------|-------------|-----------------|
| SetNiagaraVariableLinearColor(FString) | UE 5.1 | SetNiagaraVariableLinearColor(FName) | Niagara variable setter nodes using FString parameter |
| TAssetPtr | UE 4.18 | TSoftObjectPtr | Variable type contains "TAssetPtr" |
| UProperty | UE 4.25 | FProperty | Reflect metadata referencing UProperty |
| BindAction (legacy input) | UE 5.1 | Enhanced Input system (UInputAction + UInputMappingContext) | Input binding nodes without Enhanced Input |
| FHitResult::Actor | UE 5.0 | FHitResult::GetActor() | Direct access to FHitResult.Actor weak pointer field |

This table grows over time. Add entries when deprecated APIs are encountered during migrations.

## Migration Artifacts

A migration produces at most three files under `docs/migration/blueprint-to-cpp/{BP_Name}/`: `migration-plan.md` (the primary document, updated through every stage), `design.md` (optional, complex migrations only) and `rollback.json` (machine-readable restore information). Do not write per-section JSON files (`01-pre-migration.json` through `05-rollback.json`) or a merged `report.json`; all of that data lives inline in `migration-plan.md`. The artifact rules in the cortex-bp-migrate skill are authoritative.

## V5 Verification Checklist

- Structural compare completed (`compare_blueprints`)
- Property and default-value parity reviewed
- Logic coverage validated for migrated groups
- Dependency impact checked (children/referencers)
- Level instance behavior sanity-checked
- Dependents recompiled after the in-place save

## Medium-Level Component Classification

| Component Case | Medium-Level Handling |
|---------------|-----------------------|
| Core identity/capability component | Migrate declaration to C++ (`CreateDefaultSubobject`) |
| Asset/config-only component tuning | Keep values in BP Class Defaults |
| Visual-only designer component | Keep in BP unless needed for reusable base behavior |
| Complex runtime logic in component graph | Migrate logic to C++; keep editor-facing tuning in BP |

## Visual Sync Classification (Construction Script)

During migration analysis, classify `UserConstructionScript` nodes into two buckets. These are hard rules — not heuristics.

### ALWAYS Stays in Blueprint UserConstructionScript

These operations encode material-specific slot indices, effect parameter names, or visual tuning values owned by artists/designers. Moving them to C++ creates unnecessary coupling.

| Function | Reason |
|----------|--------|
| `SetDefaultCustomPrimitiveDataFloat` | Material slot index — asset-internal knowledge |
| `SetDefaultCustomPrimitiveDataVector4` | Material slot index — asset-internal knowledge |
| `SetNiagaraVariable*` (any variant) | Effect parameter name — designer-owned |
| `SetLightColor` | Visual tuning |
| `SetIntensity` | Visual tuning |
| `SetMaterial`, `SetMaterialByName` | Material slot assignment |
| `SetScalarParameterValue` | Dynamic material instance parameter |
| `SetVectorParameterValue` | Dynamic material instance parameter |
| `SetTextureParameterValue` | Dynamic material instance parameter |
| `CreateDynamicMaterialInstance` | Must stay paired with its parameter setters |
| `SetStaticMesh`, `SetSkeletalMesh` | Visual asset assignment |
| `SetVisibility`, `SetHiddenInGame` | Visual toggle |
| `SetCustomDepthStencilValue` | Rendering feature tied to visual effects |

General heuristic: if the function's primary purpose is controlling what the player sees and the values are iterated on by artists/designers, it stays in Blueprint.

### Moves to C++ OnConstruction

- Component transforms (`SetRelativeLocation`, `SetWorldScale3D`, etc.)
- `AddTag`, `SetCollisionProfileName`, `SetGenerateOverlapEvents`
- Pure gameplay state initialization with no asset-internal knowledge

### Rules

- If `UserConstructionScript` contains ONLY visual-sync nodes, do NOT generate `OnConstruction()` at all.
- `OnConstruction` (C++) runs before `UserConstructionScript` (BP) in the construction pipeline — they are sequential, not independent. BP visual sync can depend on state set by C++ structural init.
- For actors with 500+ level instances, flag visual sync as a performance recommendation in the migration report, but default to keeping in Blueprint for designer accessibility.

### Migration Plan Schema

Visual sync items use `target: "blueprint"` with `reason: "visual_sync"`:

```json
{
  "name": "SetLightColor chain",
  "kind": "construction_script_nodes",
  "target": "blueprint",
  "reason": "visual_sync",
  "pass": null,
  "group": "Visual Feedback"
}
```

## Cleanup Order Rule

When removing migrated Blueprint content, always clean consumers before producers:
1. Reparent to C++ class
2. Disconnect migrated event graph nodes — use `graph_cmd` `disconnect` to break the exec
   output pin on each event entry node (the pin name comes from `get_subgraph`, normally `then`),
   then remove the dead chains with `blueprint_cmd` `delete_orphaned_nodes` (event entry nodes
   are preserved). To retire the event entry itself with the chain it exclusively owns, use
   `graph_cmd` `remove_nodes` with the event's `node_ids` and `cascade_exec_chain: true`
   (preview, then apply). Never delete nodes one by one with `graph.remove_node`.
3. Remove migrated functions — verify compile after each
4. Remove migrated variables — verify compile after each
5. Remove migrated SCS components — verify compile after each

## V6 Migration Pipeline

The migration workflow uses a 4-stage pipeline:

| Stage | Purpose | Gate |
|-------|---------|------|
| **ANALYZE** | Conversational goals + technical analysis → migration design | User approves design |
| **PLAN** | Generate granular task list with complete C++ code | User approves plan |
| **EXECUTE** | Run phase workflows with checkpoint verification | Auto-verify checkpoint |
| **COMPLETE** | Verify, present results, save, backup decision, final report | User approves finalize |

Entry point: `/cortex-bp-migrate <BlueprintPath>` (supports `--audit` and `--resume`)

### Plan Document

Location: `docs/migration/blueprint-to-cpp/{BP_Name}/migration-plan.md`

The plan document has YAML frontmatter for machine-readable state (status, current_task, failed_task, phase) and a markdown body with numbered tasks. Generated C++ code lives in `docs/migration/blueprint-to-cpp/{BP_Name}/generated/`.

Key principle: all C++ code is generated during PLAN stage. The EXECUTE stage writes pre-generated code to disk — it does not derive code on the fly.

### Design Reference

- Pipeline design and phase guides: the `cortex-bp-migrate` skill and `resources/bp-migration-*.md`
