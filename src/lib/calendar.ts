export type CalendarEvent = { id:string; title:string; description?:string; start:string; durationMinutes?:number };
const icsEscape=(value:string)=>value.replace(/\\/g,"\\\\").replace(/;/g,"\\;").replace(/,/g,"\\,").replace(/\r?\n/g,"\\n");
const icsDate=(value:Date)=>value.toISOString().replace(/[-:]/g,"").replace(/\.\d{3}Z$/, "Z");
export function downloadCalendar(events:CalendarEvent[],filename="captain-halim-academy-schedule.ics"){
 const lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//CAPTAIN HALIM ACADEMY//Training Schedule//AR","CALSCALE:GREGORIAN"];
 for(const event of events){const start=new Date(event.start);if(Number.isNaN(start.getTime()))continue;const end=new Date(start.getTime()+(event.durationMinutes||120)*60000);lines.push("BEGIN:VEVENT",`UID:${event.id}@captainhalimacademy`,`DTSTAMP:${icsDate(new Date())}`,`DTSTART:${icsDate(start)}`,`DTEND:${icsDate(end)}`,`SUMMARY:${icsEscape(event.title)}`,`DESCRIPTION:${icsEscape(event.description||"")}`,"END:VEVENT")}
 lines.push("END:VCALENDAR");const blob=new Blob([lines.join("\r\n")],{type:"text/calendar;charset=utf-8"});const url=URL.createObjectURL(blob);const anchor=document.createElement("a");anchor.href=url;anchor.download=filename;anchor.click();URL.revokeObjectURL(url);
}
