<script lang="ts">
	import { enhance } from '$app/forms';
	import { withProgress } from '#lib/progress.svelte.ts';
	import TriangleAlert from '@lucide/svelte/icons/triangle-alert';
	import RotateCcw from '@lucide/svelte/icons/rotate-ccw';
	import Award from '@lucide/svelte/icons/award';
	import Lock from '@lucide/svelte/icons/lock';
	import { codeFormatProblem, exampleCode } from '#lib/code-format.ts';
	import * as Tabs from '#lib/components/ui/tabs/index.js';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import AppSelect from '#lib/components/app/AppSelect.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data, form } = $props();
	const s = $derived(data.settings);
	let name = $state('');
	let year = $state(0);
	let confirmText = $state('');
	let busy = $state(false);
	$effect.pre(() => {
		name = s.app_name;
		year = s.event_year;
	});

	// Participant code format (editable copy + live preview)
	// Fresh editable copy whenever the page data changes (e.g. after saving).
	const cf = $derived.by(() => {
		const copy = $state({ ...data.codeFormat });
		return copy;
	});
	const cfUpper = $derived({
		prefix: cf.prefix.trim().toUpperCase(),
		child: cf.child.trim().toUpperCase(),
		team: cf.team.trim().toUpperCase(),
		digits: Number(cf.digits)
	});
	const cfProblem = $derived(codeFormatProblem(cfUpper));
	const cfLocked = $derived(data.codeFormatLocked);
	const examples = $derived(
		cfProblem
			? []
			: [
					{
						label: t('codefmt.example_boy'),
						code: exampleCode(cfUpper.child, cfUpper, {
							group: '3',
							gender: 'M',
							year: s.event_year
						})
					},
					{
						label: t('codefmt.example_girl'),
						code: exampleCode(cfUpper.child, cfUpper, {
							group: '1',
							gender: 'F',
							year: s.event_year,
							seq: 2
						})
					},
					{
						label: t('codefmt.example_team'),
						code: exampleCode(cfUpper.team, cfUpper, { group: '2', year: s.event_year })
					}
				]
	);
</script>

<svelte:head><title>{t('admin.settings.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<PageHeader title={t('admin.settings.title')}>
		{#snippet actions()}
			<Button href="/admin/settings/certificate" variant="outline"
				><Award />{t('cert.title')}</Button
			>
		{/snippet}
	</PageHeader>
	<FormFeedback {form} />

	<Tabs.Root value="general">
		<Tabs.List variant="line" class="h-auto flex-wrap">
			<Tabs.Trigger value="general" class="px-4 py-2">{t('admin.settings.general')}</Tabs.Trigger>
			<Tabs.Trigger value="desk" class="px-4 py-2">{t('desk.logins')}</Tabs.Trigger>
			<Tabs.Trigger value="reset" class="px-4 py-2">{t('admin.settings.reset_title')}</Tabs.Trigger>
		</Tabs.List>

		<Tabs.Content value="general" class="mt-4">
			<form
				method="POST"
				action="?/save"
				use:enhance={withProgress()}
				class="grid grid-cols-1 gap-6"
			>
				<Card.Root>
					<Card.Header><Card.Title>{t('admin.settings.general')}</Card.Title></Card.Header>
					<Card.Content class="grid gap-5">
						<div class="grid gap-4 sm:grid-cols-3">
							<div class="grid gap-2 sm:col-span-2">
								<Label for="s-name">{t('admin.settings.app_name')}</Label><Input
									id="s-name"
									name="app_name"
									required
									bind:value={name}
								/>
							</div>
							<div class="grid gap-2">
								<Label for="s-year">{t('admin.settings.event_year')}</Label><Input
									id="s-year"
									name="event_year"
									type="number"
									min="2000"
									max="2100"
									required
									bind:value={year}
								/>
							</div>
						</div>
						<p class="text-muted-foreground text-sm">
							{t('admin.settings.title_preview', { title: `${name} ${year}` })}
						</p>
						<div class="grid gap-2 sm:max-w-xs">
							<Label for="s-locale">{t('admin.settings.default_locale')}</Label>
							<AppSelect
								id="s-locale"
								name="default_locale"
								value={s.default_locale}
								options={[
									{ value: 'en', label: 'English' },
									{ value: 'ta', label: 'தமிழ்' }
								]}
							/>
						</div>
						<div class="bg-muted/60 flex items-center gap-4 rounded-xl p-4">
							<img src="/logo.png" alt="" width="56" height="56" class="rounded-full" />
							<div>
								<p class="font-semibold">{t('admin.settings.logo')}</p>
								<p class="text-muted-foreground text-sm">{t('admin.settings.logo_help')}</p>
							</div>
						</div>
					</Card.Content>
				</Card.Root>
				<Card.Root>
					<Card.Header>
						<Card.Title>{t('admin.settings.accounts')}</Card.Title>
						<Card.Description>{t('admin.settings.pattern_help')}</Card.Description>
					</Card.Header>
					<Card.Content class="grid gap-4 sm:grid-cols-3">
						<div class="grid gap-2">
							<Label for="s-user">{t('admin.settings.username_pattern')}</Label><Input
								id="s-user"
								name="username_pattern"
								required
								value={s.username_pattern}
								class="font-mono"
							/>
						</div>
						<div class="grid gap-2">
							<Label for="s-pass">{t('admin.settings.password_pattern')}</Label><Input
								id="s-pass"
								name="password_pattern"
								required
								value={s.password_pattern}
								class="font-mono"
							/>
						</div>
						<div class="grid gap-2">
							<Label for="s-delay">{t('admin.settings.autosave_delay')}</Label><Input
								id="s-delay"
								name="autosave_delay_ms"
								type="number"
								min="200"
								max="10000"
								value={s.autosave_delay_ms}
							/>
						</div>
					</Card.Content>
				</Card.Root>
				<div><Button type="submit" size="lg">{t('common.save')}</Button></div>
			</form>

			{#if data.codeFormatReady}
				<form method="POST" action="?/codeFormat" use:enhance={withProgress()} class="mt-6">
					<Card.Root>
						<Card.Header>
							<Card.Title>{t('codefmt.title')}</Card.Title>
							<Card.Description>{t('codefmt.help')}</Card.Description>
						</Card.Header>
						<Card.Content class="grid gap-5">
							{#if cfLocked}
								<Alert.Root
									><Lock /><Alert.Description class="text-base"
										>{t('codefmt.locked')}</Alert.Description
									></Alert.Root
								>
							{/if}
							<div class="grid gap-4 sm:grid-cols-4">
								<div class="grid gap-2 sm:col-span-3">
									<Label for="cf-prefix">{t('codefmt.prefix')}</Label>
									<Input
										id="cf-prefix"
										name="prefix"
										required
										maxlength={12}
										disabled={cfLocked}
										bind:value={cf.prefix}
										class="font-mono uppercase"
									/>
								</div>
								<div class="grid gap-2">
									<Label for="cf-digits">{t('codefmt.digits')}</Label>
									<Input
										id="cf-digits"
										name="digits"
										type="number"
										min="2"
										max="6"
										required
										disabled={cfLocked}
										bind:value={cf.digits}
									/>
								</div>
							</div>
							<div class="grid gap-4 sm:grid-cols-2">
								<div class="grid gap-2">
									<Label for="cf-child">{t('codefmt.child')}</Label>
									<Input
										id="cf-child"
										name="child"
										required
										disabled={cfLocked}
										bind:value={cf.child}
										class="font-mono uppercase"
									/>
								</div>
								<div class="grid gap-2">
									<Label for="cf-team">{t('codefmt.team')}</Label>
									<Input
										id="cf-team"
										name="team"
										required
										disabled={cfLocked}
										bind:value={cf.team}
										class="font-mono uppercase"
									/>
								</div>
							</div>
							<p class="text-muted-foreground text-sm">{t('codefmt.tokens')}</p>
							{#if cfProblem}
								<p class="text-destructive text-sm">{t('error.CODE_FORMAT_INVALID')}</p>
							{:else}
								<div class="bg-muted/60 grid gap-1 rounded-xl p-4 text-sm">
									<p class="font-semibold">{t('codefmt.preview')}</p>
									{#each examples as ex (ex.label)}
										<p>
											<span class="text-muted-foreground">{ex.label}:</span>
											<span class="font-mono font-semibold">{ex.code}</span>
										</p>
									{/each}
								</div>
							{/if}
							{#if !cfLocked}
								<div>
									<Button type="submit" disabled={!!cfProblem}>{t('common.save')}</Button>
								</div>
							{/if}
						</Card.Content>
					</Card.Root>
				</form>
			{/if}
		</Tabs.Content>

		<Tabs.Content value="desk" class="mt-4 grid gap-6">
			<Card.Root>
				<Card.Header>
					<Card.Title>{t('desk.logins')}</Card.Title>
					<Card.Description>{t('desk.logins_help')}</Card.Description>
				</Card.Header>
				<Card.Content>
					<form
						method="POST"
						action="?/deskCreate"
						use:enhance={withProgress()}
						class="grid items-end gap-4 sm:grid-cols-[1fr_1fr_1fr_auto]"
					>
						<div class="grid gap-2">
							<Label for="d-name">{t('admin.judges.display_name')}</Label>
							<Input id="d-name" name="display_name" required placeholder="Front desk 1" />
						</div>
						<div class="grid gap-2">
							<Label for="d-user">{t('admin.judges.username')}</Label>
							<Input
								id="d-user"
								name="username"
								required
								autocomplete="off"
								placeholder="desk1"
								class="font-mono"
							/>
						</div>
						<div class="grid gap-2">
							<Label for="d-pass">{t('admin.judges.password')}</Label>
							<Input
								id="d-pass"
								name="password"
								required
								autocomplete="new-password"
								class="font-mono"
							/>
						</div>
						<Button type="submit">{t('desk.add')}</Button>
					</form>
				</Card.Content>
			</Card.Root>

			{#if data.deskAccounts.length}
				<Card.Root class="py-0">
					<ul class="divide-y">
						{#each data.deskAccounts as d (d.id)}
							<li class="flex flex-wrap items-center gap-3 p-4">
								<div class="min-w-40 flex-1">
									<p class="font-semibold">{d.display_name}</p>
									<p class="text-muted-foreground font-mono text-sm">{d.username}</p>
								</div>
								<form
									method="POST"
									action="?/deskPassword"
									use:enhance={withProgress()}
									class="flex items-center gap-2"
								>
									<input type="hidden" name="id" value={d.id} />
									<Input
										name="password"
										required
										autocomplete="new-password"
										placeholder={t('desk.new_password')}
										aria-label="{t('desk.new_password')}: {d.username}"
										class="w-40 font-mono"
									/>
									<Button type="submit" variant="outline" size="sm">{t('common.save')}</Button>
								</form>
								<form method="POST" action="?/deskActive" use:enhance={withProgress()}>
									<input type="hidden" name="id" value={d.id} />
									<input type="hidden" name="active" value={d.is_active ? 'false' : 'true'} />
									<Button type="submit" size="sm" variant={d.is_active ? 'outline' : 'default'}
										>{d.is_active ? t('desk.turn_off') : t('desk.turn_on')}</Button
									>
								</form>
							</li>
						{/each}
					</ul>
				</Card.Root>
			{/if}
		</Tabs.Content>

		<Tabs.Content value="reset" class="mt-4">
			<Card.Root class="border-destructive/40">
				<form
					method="POST"
					action="?/reset"
					use:enhance={() => {
						busy = true;
						return async ({ update }) => {
							busy = false;
							confirmText = '';
							await update();
						};
					}}
				>
					<Card.Header>
						<Card.Title class="text-destructive flex items-center gap-2"
							><RotateCcw />{t('admin.settings.reset_title')}</Card.Title
						>
					</Card.Header>
					<Card.Content class="grid gap-4">
						<Alert.Root variant="destructive"
							><TriangleAlert /><Alert.Description class="text-base"
								>{t('admin.settings.reset_body')}</Alert.Description
							></Alert.Root
						>
						<div class="grid gap-2 sm:max-w-xs">
							<Label for="s-reset">{t('admin.settings.reset_confirm_label')}</Label>
							<Input
								id="s-reset"
								name="confirm"
								autocomplete="off"
								bind:value={confirmText}
								placeholder="RESET"
								class="font-mono"
							/>
						</div>
						<div>
							<Button
								type="submit"
								variant="solidDestructive"
								disabled={confirmText !== 'RESET' || busy}
								data-testid="reset-button">{t('admin.settings.reset_button')}</Button
							>
						</div>
					</Card.Content>
				</form>
			</Card.Root>
		</Tabs.Content>
	</Tabs.Root>
</div>
