-- ONE WORLD: editable Korean source text for automatic welcome messages.
-- Run once in Supabase SQL Editor after the original welcome-message migration.

alter table public.welcome_message_settings
  add column if not exists body_ko text;

update public.welcome_message_settings
set body_ko = '🌍 ONE WORLD에 오신 것을 환영합니다!

안녕하세요! 반갑습니다. 😊

ONE WORLD는 전 세계 사람들이 서로의 일상과 문화, 생각을 나누며 소통하는 글로벌 커뮤니티입니다.

🌏 다른 나라 사람들과 실시간 채팅
💬 자유로운 이야기와 사진 공유
❓ 세계 여러 나라에 질문하기
📊 글로벌 투표와 다양한 활동 참여

어느 나라에서 오셨든 편하게 참여해 주세요!

여러분의 이야기가 ONE WORLD를 더욱 특별하게 만들어 줍니다.

앞으로 즐거운 만남과 소통이 가득하시길 바랍니다. ❤️

운영자 Honeylife 드림'
where id = true and body_ko is null;

alter table public.welcome_message_settings
  alter column body_ko set not null;

drop policy if exists welcome_settings_admin_select on public.welcome_message_settings;
drop policy if exists welcome_settings_admin_update on public.welcome_message_settings;

create policy welcome_settings_admin_select
on public.welcome_message_settings
for select to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.is_admin = true
  )
);

create policy welcome_settings_admin_update
on public.welcome_message_settings
for update to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.is_admin = true
  )
)
with check (
  exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.is_admin = true
  )
);

grant select, update on public.welcome_message_settings to authenticated;

create or replace function public.send_one_world_welcome_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_created_at timestamptz;
  v_enabled_at timestamptz;
  v_sender_id uuid;
  v_lang text;
  v_body text;
  v_custom_body text;
  v_message_id uuid;
  v_translations jsonb := '{
    "ko":"🌍 ONE WORLD에 오신 것을 환영합니다!\n\n안녕하세요! 반갑습니다. 😊\n\nONE WORLD는 전 세계 사람들이 서로의 일상과 문화, 생각을 나누며 소통하는 글로벌 커뮤니티입니다.\n\n🌏 다른 나라 사람들과 실시간 채팅\n💬 자유로운 이야기와 사진 공유\n❓ 세계 여러 나라에 질문하기\n📊 글로벌 투표와 다양한 활동 참여\n\n어느 나라에서 오셨든 편하게 참여해 주세요!\n\n여러분의 이야기가 ONE WORLD를 더욱 특별하게 만들어 줍니다.\n\n앞으로 즐거운 만남과 소통이 가득하시길 바랍니다. ❤️\n\n운영자 Honeylife 드림",
    "en":"🌍 Welcome to ONE WORLD!\n\nHello, and it is lovely to meet you! 😊\n\nONE WORLD is a global community where people from around the world share everyday life, cultures, and ideas.\n\n🌏 Chat with people in other countries\n💬 Share stories and photos\n❓ Ask questions to people around the world\n📊 Join global polls and activities\n\nWherever you are from, please feel free to join in!\n\nYour stories make ONE WORLD more special.\n\nWishing you many wonderful connections and conversations. ❤️\n\nBest wishes,\nHoneylife, Site Administrator",
    "ja":"🌍 ONE WORLDへようこそ！\n\nこんにちは！お会いできてうれしいです。😊\n\nONE WORLDは、世界中の人々が日常や文化、考えを共有し、交流するグローバルコミュニティです。\n\n🌏 世界の人々とリアルタイムチャット\n💬 日常の話や写真を共有\n❓ 世界の人々に質問\n📊 世界の投票やさまざまな活動に参加\n\nどの国からでも、気軽にご参加ください！\n\n皆さんの投稿がONE WORLDをより特別な場所にします。\n\n素敵な出会いと交流がたくさんありますように。❤️\n\n運営者 Honeylife",
    "zh":"🌍 欢迎加入 ONE WORLD！\n\n你好！很高兴认识你。😊\n\nONE WORLD 是一个全球社区，让世界各地的人们分享日常生活、文化和想法，彼此交流。\n\n🌏 与其他国家的人实时聊天\n💬 分享故事和照片\n❓ 向世界各地的人提问\n📊 参与全球投票和各种活动\n\n无论你来自哪个国家，都欢迎轻松参与！\n\n你的分享让 ONE WORLD 更加精彩。\n\n祝你在这里结识新朋友，享受愉快的交流。❤️\n\n网站管理员 Honeylife",
    "es":"🌍 ¡Te damos la bienvenida a ONE WORLD!\n\n¡Hola! Es un placer conocerte. 😊\n\nONE WORLD es una comunidad global donde personas de todo el mundo comparten su vida diaria, culturas e ideas.\n\n🌏 Chatea en tiempo real con personas de otros países\n💬 Comparte historias y fotos\n❓ Haz preguntas a personas de todo el mundo\n📊 Participa en encuestas y actividades globales\n\n¡Sea cual sea tu país, participa con confianza!\n\nTus historias hacen que ONE WORLD sea aún más especial.\n\nTe deseamos muchos encuentros y conversaciones agradables. ❤️\n\nAdministrador, Honeylife",
    "vi":"🌍 Chào mừng bạn đến với ONE WORLD!\n\nXin chào! Rất vui được gặp bạn. 😊\n\nONE WORLD là cộng đồng toàn cầu nơi mọi người chia sẻ cuộc sống hằng ngày, văn hóa và suy nghĩ để kết nối với nhau.\n\n🌏 Trò chuyện trực tiếp với mọi người ở các quốc gia khác\n💬 Chia sẻ câu chuyện và hình ảnh\n❓ Đặt câu hỏi cho mọi người trên thế giới\n📊 Tham gia bình chọn và hoạt động toàn cầu\n\nDù bạn đến từ đâu, hãy thoải mái tham gia nhé!\n\nNhững chia sẻ của bạn làm ONE WORLD trở nên đặc biệt hơn.\n\nChúc bạn có thật nhiều cuộc gặp gỡ và trò chuyện vui vẻ. ❤️\n\nQuản trị viên, Honeylife",
    "fr":"🌍 Bienvenue sur ONE WORLD !\n\nBonjour, ravi(e) de faire votre connaissance ! 😊\n\nONE WORLD est une communauté mondiale où chacun partage son quotidien, sa culture et ses idées.\n\n🌏 Discutez en direct avec des personnes d’autres pays\n💬 Partagez des récits et des photos\n❓ Posez des questions au monde entier\n📊 Participez à des sondages et activités mondiaux\n\nQuel que soit votre pays, participez librement !\n\nVos partages rendent ONE WORLD encore plus spécial.\n\nNous vous souhaitons de belles rencontres et de beaux échanges. ❤️\n\nL’administrateur, Honeylife",
    "de":"🌍 Willkommen bei ONE WORLD!\n\nHallo! Schön, dich kennenzulernen. 😊\n\nONE WORLD ist eine globale Community, in der Menschen aus aller Welt ihren Alltag, ihre Kultur und ihre Gedanken teilen.\n\n🌏 Chatte live mit Menschen aus anderen Ländern\n💬 Teile Geschichten und Fotos\n❓ Stelle Menschen weltweit Fragen\n📊 Nimm an globalen Umfragen und Aktivitäten teil\n\nGanz gleich, woher du kommst – mach einfach mit!\n\nDeine Beiträge machen ONE WORLD zu etwas Besonderem.\n\nWir wünschen dir viele schöne Begegnungen und Gespräche. ❤️\n\nAdministrator, Honeylife",
    "pt":"🌍 Boas-vindas ao ONE WORLD!\n\nOlá! É um prazer conhecer você. 😊\n\nONE WORLD é uma comunidade global onde pessoas do mundo todo compartilham o dia a dia, culturas e ideias.\n\n🌏 Converse em tempo real com pessoas de outros países\n💬 Compartilhe histórias e fotos\n❓ Faça perguntas a pessoas do mundo todo\n📊 Participe de enquetes e atividades globais\n\nSeja qual for o seu país, participe à vontade!\n\nSuas histórias tornam o ONE WORLD ainda mais especial.\n\nDesejamos a você ótimos encontros e conversas. ❤️\n\nAdministrador, Honeylife",
    "hi":"🌍 ONE WORLD में आपका स्वागत है!\n\nनमस्ते! आपसे मिलकर खुशी हुई। 😊\n\nONE WORLD एक वैश्विक समुदाय है जहाँ दुनिया भर के लोग अपनी रोज़मर्रा की ज़िंदगी, संस्कृति और विचार साझा करते हैं।\n\n🌏 दूसरे देशों के लोगों से लाइव चैट करें\n💬 कहानियाँ और तस्वीरें साझा करें\n❓ दुनिया भर के लोगों से सवाल पूछें\n📊 वैश्विक मतदान और गतिविधियों में भाग लें\n\nआप किसी भी देश से हों, बेझिझक शामिल हों!\n\nआपकी बातें ONE WORLD को और खास बनाती हैं।\n\nआपको यहाँ अच्छे परिचय और आनंददायक बातचीत की शुभकामनाएँ। ❤️\n\nव्यवस्थापक, Honeylife",
    "ar":"🌍 أهلاً بك في ONE WORLD!\n\nمرحباً! يسعدنا التعرف إليك. 😊\n\nONE WORLD مجتمع عالمي يتبادل فيه الناس من مختلف أنحاء العالم تفاصيل حياتهم اليومية وثقافاتهم وأفكارهم.\n\n🌏 تحدث مباشرةً مع أشخاص من بلدان أخرى\n💬 شارك القصص والصور\n❓ اطرح الأسئلة على أشخاص من حول العالم\n📊 شارك في الاستطلاعات والأنشطة العالمية\n\nمهما كان بلدك، شارك بكل راحة!\n\nمشاركاتك تجعل ONE WORLD أكثر تميزاً.\n\nنتمنى لك لقاءات جميلة وحوارات ممتعة. ❤️\n\nمدير الموقع، Honeylife",
    "ru":"🌍 Добро пожаловать в ONE WORLD!\n\nЗдравствуйте! Очень рады знакомству. 😊\n\nONE WORLD — это международное сообщество, где люди со всего мира делятся повседневной жизнью, культурой и идеями.\n\n🌏 Общайтесь в реальном времени с людьми из других стран\n💬 Делитесь историями и фотографиями\n❓ Задавайте вопросы людям по всему миру\n📊 Участвуйте в глобальных опросах и мероприятиях\n\nИз какой бы страны вы ни были, присоединяйтесь!\n\nВаши истории делают ONE WORLD особенным.\n\nЖелаем вам приятных знакомств и общения. ❤️\n\nАдминистратор, Honeylife",
    "id":"🌍 Selamat datang di ONE WORLD!\n\nHalo! Senang berkenalan dengan Anda. 😊\n\nONE WORLD adalah komunitas global tempat orang-orang dari seluruh dunia berbagi kehidupan sehari-hari, budaya, dan pemikiran.\n\n🌏 Mengobrol langsung dengan orang dari negara lain\n💬 Bagikan cerita dan foto\n❓ Ajukan pertanyaan kepada orang di seluruh dunia\n📊 Ikuti jajak pendapat dan kegiatan global\n\nDari negara mana pun Anda berasal, silakan bergabung!\n\nCerita Anda membuat ONE WORLD semakin istimewa.\n\nSemoga Anda mendapatkan banyak pertemanan dan percakapan menyenangkan. ❤️\n\nAdministrator, Honeylife",
    "bn":"🌍 ONE WORLD-এ স্বাগতম!\n\nহ্যালো! আপনার সঙ্গে পরিচিত হয়ে ভালো লাগল। 😊\n\nONE WORLD একটি বৈশ্বিক কমিউনিটি, যেখানে সারা বিশ্বের মানুষ দৈনন্দিন জীবন, সংস্কৃতি ও ভাবনা ভাগ করে নেন।\n\n🌏 অন্য দেশের মানুষের সঙ্গে সরাসরি চ্যাট করুন\n💬 গল্প ও ছবি শেয়ার করুন\n❓ বিশ্বের মানুষের কাছে প্রশ্ন করুন\n📊 বৈশ্বিক ভোট ও বিভিন্ন কার্যক্রমে অংশ নিন\n\nআপনি যে দেশ থেকেই আসুন, স্বাচ্ছন্দ্যে যোগ দিন!\n\nআপনার গল্প ONE WORLD-কে আরও বিশেষ করে তোলে।\n\nআপনার জন্য আনন্দময় পরিচয় ও কথোপকথন কামনা করি। ❤️\n\nপ্রশাসক, Honeylife",
    "tr":"🌍 ONE WORLD''e hoş geldiniz!\n\nMerhaba! Tanıştığımıza memnun oldum. 😊\n\nONE WORLD, dünyanın dört bir yanındaki insanların günlük yaşamlarını, kültürlerini ve fikirlerini paylaştığı küresel bir topluluktur.\n\n🌏 Diğer ülkelerden insanlarla canlı sohbet edin\n💬 Hikâyelerinizi ve fotoğraflarınızı paylaşın\n❓ Dünyanın dört bir yanındaki insanlara sorular sorun\n📊 Küresel anketlere ve etkinliklere katılın\n\nHangi ülkeden olursanız olun, bize katılın!\n\nPaylaşımlarınız ONE WORLD''ü daha özel kılar.\n\nSize güzel tanışmalar ve keyifli sohbetler dileriz. ❤️\n\nYönetici, Honeylife",
    "th":"🌍 ยินดีต้อนรับสู่ ONE WORLD!\n\nสวัสดี! ยินดีที่ได้รู้จัก 😊\n\nONE WORLD คือชุมชนระดับโลกที่ผู้คนจากทั่วโลกแบ่งปันชีวิตประจำวัน วัฒนธรรม และความคิดเห็น\n\n🌏 แชตสดกับผู้คนจากประเทศอื่น\n💬 แบ่งปันเรื่องราวและรูปภาพ\n❓ ถามคำถามกับผู้คนทั่วโลก\n📊 เข้าร่วมโพลและกิจกรรมระดับโลก\n\nไม่ว่าคุณจะมาจากประเทศใด เชิญเข้าร่วมได้อย่างสบายใจ!\n\nเรื่องราวของคุณทำให้ ONE WORLD พิเศษยิ่งขึ้น\n\nขอให้คุณได้พบเพื่อนใหม่และบทสนทนาที่น่าประทับใจ ❤️\n\nผู้ดูแลเว็บไซต์ Honeylife",
    "it":"🌍 Benvenuto su ONE WORLD!\n\nCiao! È un piacere conoscerti. 😊\n\nONE WORLD è una comunità globale in cui persone di tutto il mondo condividono vita quotidiana, culture e idee.\n\n🌏 Chatta in tempo reale con persone di altri paesi\n💬 Condividi storie e foto\n❓ Fai domande a persone di tutto il mondo\n📊 Partecipa a sondaggi e attività globali\n\nQualunque sia il tuo paese, partecipa liberamente!\n\nLe tue storie rendono ONE WORLD ancora più speciale.\n\nTi auguriamo tanti bei incontri e conversazioni. ❤️\n\nAmministratore, Honeylife",
    "nl":"🌍 Welkom bij ONE WORLD!\n\nHallo! Leuk om je te ontmoeten. 😊\n\nONE WORLD is een wereldwijde community waar mensen hun dagelijks leven, culturen en ideeën met elkaar delen.\n\n🌏 Chat live met mensen uit andere landen\n💬 Deel verhalen en foto’s\n❓ Stel vragen aan mensen over de hele wereld\n📊 Doe mee aan wereldwijde polls en activiteiten\n\nWaar je ook vandaan komt, voel je vrij om mee te doen!\n\nJouw verhalen maken ONE WORLD extra bijzonder.\n\nWe wensen je veel mooie ontmoetingen en gesprekken. ❤️\n\nBeheerder, Honeylife",
    "pl":"🌍 Witamy w ONE WORLD!\n\nCześć! Miło Cię poznać. 😊\n\nONE WORLD to globalna społeczność, w której ludzie z całego świata dzielą się codziennym życiem, kulturą i pomysłami.\n\n🌏 Rozmawiaj na żywo z osobami z innych krajów\n💬 Dziel się historiami i zdjęciami\n❓ Zadawaj pytania ludziom na całym świecie\n📊 Bierz udział w globalnych ankietach i aktywnościach\n\nNiezależnie od kraju, z którego pochodzisz, dołącz do nas!\n\nTwoje historie sprawiają, że ONE WORLD jest wyjątkowe.\n\nŻyczymy Ci wielu miłych spotkań i rozmów. ❤️\n\nAdministrator, Honeylife",
    "tl":"🌍 Maligayang pagdating sa ONE WORLD!\n\nKumusta! Ikinagagalak kitang makilala. 😊\n\nAng ONE WORLD ay isang pandaigdigang komunidad kung saan nagbabahagi ang mga tao ng kanilang pang-araw-araw na buhay, kultura, at mga ideya.\n\n🌏 Makipag-chat nang live sa mga tao mula sa ibang bansa\n💬 Magbahagi ng mga kuwento at larawan\n❓ Magtanong sa mga tao sa buong mundo\n📊 Makilahok sa mga pandaigdigang botohan at aktibidad\n\nSaan ka man nagmula, malaya kang makilahok!\n\nMas nagiging espesyal ang ONE WORLD dahil sa iyong mga kuwento.\n\nNawa''y magkaroon ka ng magagandang bagong kakilala at masayang usapan. ❤️\n\nAdministrator, Honeylife"
  }'::jsonb;
begin
  select s.body_ko into v_custom_body
    from public.welcome_message_settings s where s.id = true;
  if nullif(trim(v_custom_body), '') is not null then
    v_translations := jsonb_set(v_translations, '{ko}', to_jsonb(v_custom_body), true);
  end if;

  select u.created_at into v_created_at
    from auth.users u where u.id = new.id;
  select s.enabled_at into v_enabled_at
    from public.welcome_message_settings s where s.id = true;

  -- Never send retroactively to accounts created before activation.
  if v_created_at is null or v_enabled_at is null or v_created_at < v_enabled_at then
    return new;
  end if;

  -- Only the actual administrator profile named Honeylife can be the sender.
  select p.id into v_sender_id
    from public.profiles p
   where p.nickname = 'Honeylife' and p.is_admin = true
   order by p.id
   limit 1;
  if v_sender_id is null or v_sender_id = new.id then
    return new;
  end if;

  v_lang := lower(coalesce(nullif(new.preferred_lang, ''), nullif((select u.raw_user_meta_data ->> 'preferred_lang' from auth.users u where u.id = new.id), ''), 'en'));
  if not (v_translations ? v_lang) then v_lang := 'en'; end if;
  v_body := v_translations ->> v_lang;

  -- The primary key guarantees one welcome message per new member.
  if exists (select 1 from public.welcome_message_deliveries d where d.user_id = new.id) then
    return new;
  end if;

  insert into public.direct_messages (sender_id, recipient_id, body)
  values (v_sender_id, new.id, v_body)
  returning id into v_message_id;

  insert into public.welcome_message_deliveries (user_id, message_id)
  values (new.id, v_message_id)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists profiles_send_one_world_welcome_message on public.profiles;
create trigger profiles_send_one_world_welcome_message
after insert on public.profiles
for each row execute function public.send_one_world_welcome_message();


