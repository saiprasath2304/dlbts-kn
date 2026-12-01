import PDFDocument from 'pdfkit';
import { error } from '@sveltejs/kit';
import { reportFonts } from './reports/fonts.ts';
import { hasTamil } from './reports/text.ts';
import { errorCode } from './errors.ts';
import {
	FIELDS,
	eventLabel,
	fieldValues,
	normalizeConfig,
	type CertificateConfig,
	type CertificatePerson
} from '#lib/certificate.ts';

export type AssetKey = 'template' | 'sign_dp' | 'sign_dec';
export interface Asset {
	/** data:image/...;base64,... */
	dataUrl: string;
	source: 'upload' | 'local';
}

// Images dropped into src/lib/certificate-images/ (template.jpg, sign-dp.png,
// sign-dec.png) are built into the app and used when nothing is uploaded.
const LOCAL = import.meta.glob('/src/lib/certificate-images/*.{png,jpg,jpeg}', {
	eager: true,
	query: '?inline',
	import: 'default'
}) as Record<string, string>;
const LOCAL_NAMES: Record<AssetKey, string> = {
	template: 'template',
	sign_dp: 'sign-dp',
	sign_dec: 'sign-dec'
};
function localAsset(key: AssetKey): Asset | undefined {
	const hit = Object.entries(LOCAL).find(([path]) =>
		new RegExp(`/${LOCAL_NAMES[key]}\\.(png|jpe?g)$`, 'i').test(path)
	);
	return hit ? { dataUrl: hit[1], source: 'local' } : undefined;
}

export interface CertificateSetup {
	config: CertificateConfig;
	/** The admin has saved a layout at least once. */
	saved: boolean;
	assets: Partial<Record<AssetKey, Asset>>;
	/** Certificates can be downloaded: layout saved and a template exists. */
	ready: boolean;
}

/** Layout and images. Without data only tells which images exist (for showing buttons). */
export async function loadCertificateSetup(
	locals: App.Locals,
	withData = true
): Promise<CertificateSetup> {
	const { data, error: err } = await locals.supabase.rpc('certificate_config', {
		p_with_data: withData
	});
	if (err) {
		const { code } = errorCode(err);
		error(code === 'FORBIDDEN' ? 403 : 500, { message: code });
	}
	const raw = data as {
		config: unknown;
		assets: Record<string, { mime: string; data: string | null }>;
	};
	const assets: Partial<Record<AssetKey, Asset>> = {};
	for (const key of Object.keys(LOCAL_NAMES) as AssetKey[]) {
		const up = raw.assets?.[key];
		const asset = up
			? { dataUrl: up.data ? `data:${up.mime};base64,${up.data}` : '', source: 'upload' as const }
			: localAsset(key);
		if (asset) assets[key] = asset;
	}
	const saved = raw.config !== null && typeof raw.config === 'object';
	return { config: normalizeConfig(raw.config), saved, assets, ready: saved && !!assets.template };
}

const toBuffer = (dataUrl: string) =>
	Buffer.from(dataUrl.slice(dataUrl.indexOf(',') + 1), 'base64');

type PdfImage = { width: number; height: number };
type Doc = PDFKit.PDFDocument & { openImage(src: Buffer): PdfImage };

/** One A4-width page per person/event, drawn over the template image. */
export function renderCertificates(
	people: CertificatePerson[],
	setup: Pick<CertificateSetup, 'config' | 'assets'>,
	now = new Date()
): Promise<Buffer> {
	const { config, assets } = setup;
	if (!assets.template?.dataUrl) error(409, { message: 'No certificate template' });
	const fonts = reportFonts();
	const doc = new PDFDocument({ autoFirstPage: false, margin: 0 }) as Doc;
	doc.registerFont('lat-bold', fonts['lat-bold']);
	doc.registerFont('ta-bold', fonts['ta-bold']);
	const template = doc.openImage(toBuffer(assets.template.dataUrl));
	const signs = {
		sign_dp: assets.sign_dp?.dataUrl ? doc.openImage(toBuffer(assets.sign_dp.dataUrl)) : null,
		sign_dec: assets.sign_dec?.dataUrl ? doc.openImage(toBuffer(assets.sign_dec.dataUrl)) : null
	};
	const W = 595.28;
	const H = (W * template.height) / template.width;

	for (const person of people) {
		doc.addPage({ size: [W, H], margin: 0 });
		doc.image(template as never, 0, 0, { width: W, height: H });
		const values = fieldValues(
			{ ...person, event: eventLabel(person.event, config.show_gender) },
			config.held_on,
			now
		);
		for (const { key, kind } of FIELDS) {
			const f = config.fields[key];
			const value = values[key];
			if (f.hidden || value === undefined) continue;
			const x = f.x * W;
			const y = f.y * H;
			if (kind === 'text' && typeof value === 'string') {
				const fs = f.size * W;
				doc
					.font(hasTamil(value) ? 'ta-bold' : 'lat-bold')
					.fontSize(fs)
					.fillColor(config.color);
				const w = doc.widthOfString(value);
				// Vertically centred on y, like the editor preview.
				doc.text(value, f.align === 'center' ? x - w / 2 : x, y - fs * 0.68, {
					lineBreak: false
				});
			} else if (kind === 'tick') {
				const s = f.size * W;
				doc
					.save()
					.lineWidth(Math.max(1, s * 0.14))
					.lineCap('round')
					.lineJoin('round')
					.strokeColor(config.color)
					.moveTo(x - s * 0.45, y)
					.lineTo(x - s * 0.1, y + s * 0.38)
					.lineTo(x + s * 0.5, y - s * 0.42)
					.stroke()
					.restore();
			} else if (kind === 'image') {
				const img = signs[key as 'sign_dp' | 'sign_dec'];
				if (!img) continue;
				const w = f.size * W;
				const h = (w * img.height) / img.width;
				doc.image(img as never, x - w / 2, y - h / 2, { width: w, height: h });
			}
		}
	}

	return new Promise((resolve, reject) => {
		const chunks: Buffer[] = [];
		doc.on('data', (c: Buffer) => chunks.push(c));
		doc.on('end', () => resolve(Buffer.concat(chunks)));
		doc.on('error', reject);
		doc.end();
	});
}

export const pdfResponse = (pdf: Buffer, filename: string, inline = false) =>
	new Response(new Uint8Array(pdf), {
		headers: {
			'content-type': 'application/pdf',
			'content-disposition': `${inline ? 'inline' : 'attachment'}; filename="${filename.replace(/[^A-Za-z0-9._-]/g, '_')}"`,
			'cache-control': 'no-store'
		}
	});
