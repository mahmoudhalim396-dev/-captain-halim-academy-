-- Initial track records. Prices intentionally remain NULL until set by the academy owner.
insert into public.learning_tracks
(code,title_ar,title_en,description_ar,description_en,chapter_count,price,is_published)
values
('foundation','الكورس العادي – المرحلة الأولى','Foundation Course – Stage 1',
 'أساسيات الحلاقة والتشغيل','Barbering and operations fundamentals',7,null,false),
('professional','الكورس الاحترافي – المرحلة الثانية','Professional Course – Stage 2',
 'الاحتراف الفني','Advanced technical barbering',13,null,false),
('management','الكورس الاحترافي الإداري – المرحلة الثالثة','Professional Management – Stage 3',
 'إدارة وتشغيل الصالون','Salon operations and management',7,null,false)
on conflict(code) do nothing;
