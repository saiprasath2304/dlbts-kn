/** Samithis that get a login. More can be added later from Admin → Samithis. */
export const SAMITHIS = [
	'Adambakkam',
	'Brindavan Nagar',
	'Chitlapakkam',
	'Chrompet',
	'Chrompet West',
	'Jayendra Nagar',
	'Kannamal Nagar',
	'Kizhkattalai',
	'Madambakkam',
	'Madipakkam',
	'Mahalakshmi Nagar',
	'Meenambakkam',
	'Moovarasampet',
	'Nanganallur Main',
	'Nanganallur South',
	'Nanmangalam',
	'Nemilichery',
	'Pallavaram',
	'Pammal',
	'Pozhichalur',
	'Ullagaram',
	'VGP Rajakilpakkam'
];

/** Same rule as create_samithi() in SQL. */
export const samithiUsername = (name: string) => name.replace(/[^A-Za-z0-9]/g, '').toLowerCase();

export const samithiSeedSql = () =>
	`-- The ${SAMITHIS.length} Samithis and their logins (username = name without spaces, password = pwd-<username>).
do $samithis$
begin
${SAMITHIS.map((s, i) => `  perform public.create_samithi('${s.replace(/'/g, "''")}', ${i + 1});`).join('\n')}
end;
$samithis$;
`;
