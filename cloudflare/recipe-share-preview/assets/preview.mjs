const play = 'https://play.google.com/store/apps/details?id=com.bilhealth.bodyintelligencelog';

// Recipe fields are always text nodes. Never add links or fetch URLs from the recipe.
export function renderPreview(document, model, { locale, pageUrl, clipboard }) {
  const ar = /^ar(?:-|$)/i.test(locale);
  const lang = ar ? 'ar' : 'en';
  document.documentElement.lang = lang;
  document.documentElement.dir = ar ? 'rtl' : 'ltr';
  const main = document.getElementById('preview');
  const t = (en, arabic) => ar ? arabic : en;
  function el(tag, text) {
    const node = document.createElement(tag);
    if (text !== undefined) node.textContent = text;
    return node;
  }
  function link(label, href) {
    const node = el('a', label);
    node.href = href;
    node.rel = 'noopener noreferrer';
    return node;
  }
  const recipe = model.recipe;
  main.replaceChildren(el('h1', recipe.name));
  const number = new Intl.NumberFormat(lang, { maximumFractionDigits: 12 });
  main.append(el('p', t('Servings', 'عدد الحصص') + ' · ' + number.format(recipe.servings)));
  if (recipe.cookedWeightGrams !== undefined) {
    const weight = number.format(recipe.cookedWeightGrams / recipe.servings);
    main.append(el('p', t('Cooked weight per serving', 'الوزن بعد الطبخ لكل حصة') +
      ' · ' + weight + ' ' + t('g', 'غ')));
  }
  main.append(el('h2', t('Ingredients', 'المكوّنات')));
  const ingredients = el('ul');
  for (const item of recipe.ingredients) {
    ingredients.append(el('li', item.name + ' · ' + number.format(item.quantity) + ' ' + item.unit));
  }
  main.append(ingredients, el('h2', t('Method', 'طريقة التحضير')));
  const steps = el('ol');
  for (const step of recipe.steps) steps.append(el('li', step));
  main.append(steps);
  const actions = el('section');
  const copy = el('button', t('Copy recipe link', 'نسخ رابط الوصفة'));
  copy.type = 'button';
  const status = el('p');
  status.setAttribute('role', 'status');
  const manual = el('input');
  manual.type = 'text';
  manual.readOnly = true;
  manual.dir = 'ltr';
  manual.hidden = true;
  manual.setAttribute('aria-label', t('Recipe link', 'رابط الوصفة'));
  copy.addEventListener('click', async () => {
    try {
      await clipboard.writeText(pageUrl);
      manual.hidden = true;
      status.textContent = t('Recipe link copied.', 'تم نسخ رابط الوصفة.');
    } catch {
      status.textContent = t('Select and copy the link below.', 'حدّد الرابط أدناه وانسخه.');
      manual.value = pageUrl;
      manual.hidden = false;
      manual.focus();
      manual.select();
    }
  });
  const appLink = link(t('Open BIL recipe library', 'فتح مكتبة وصفات BIL'), 'bil://recipes');
  actions.append(copy, appLink);
  actions.append(status, manual);
  actions.append(el('p', t('Copy this link, then go to My Recipes in BIL and choose Open recipe link.',
    'انسخ الرابط، ثم افتح «وصفاتي» في BIL واختر «فتح رابط وصفة».')));
  actions.append(el('p', t('The sender can revoke this link before its 30-day expiry. Copies you save in BIL remain yours.',
    'يمكن للمُرسل إلغاء الرابط قبل انتهاء مدته البالغة ٣٠ يومًا. تبقى النسخ التي حفظتها في BIL لديك.')));
  actions.append(link('Google Play', play));
  if (model.appleStoreUrl) actions.append(link('App Store', model.appleStoreUrl));
  else actions.append(link(t('iOS installation support', 'دعم تثبيت iOS'), 'https://www.bilhealth.com/support'));
  main.append(actions);
}

if (typeof document !== 'undefined') {
  const model = JSON.parse(document.getElementById('recipe-data').content.textContent);
  renderPreview(document, model, {
    locale: navigator.language,
    pageUrl: location.origin + location.pathname,
    clipboard: navigator.clipboard,
  });
}
