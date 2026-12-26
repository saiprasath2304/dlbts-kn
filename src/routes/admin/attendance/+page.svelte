<script lang="ts">
	import AttendanceBoard from '#lib/components/app/AttendanceBoard.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data } = $props();
</script>

<svelte:head><title>{t('attendance.title')}</title></svelte:head>

<AttendanceBoard {data} endpoint="/api/admin/attendance" />
