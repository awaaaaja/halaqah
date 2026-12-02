export const tahfidzReportHeadings = ['Waktu WIB', 'Penyetor', 'Aktivitas', 'Mode', 'Status', 'Ayat diuji', 'Nilai']

export function tahfidzReportRows(items) {
  return items.map(row => [
    new Date(Date.parse(row.created_at) + 7 * 3600000).toISOString().slice(0,16).replace('T',' '),
    row.member_name, row.activity, row.mode, row.status, row.tested_ayahs, row.score,
  ])
}
