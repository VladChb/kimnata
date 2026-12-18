/// Перетворює код помилки на текст для користувача.
String errorText(String code) => switch (code) {
  // Вхід
  'invalid_credentials' => 'неправильна пошта або пароль',
  'email_taken' => 'ця пошта вже зареєстрована, натисніть «Увійти»',
  'too_many_attempts' => 'забагато спроб, зачекайте хвилину',
  'unauthorized' => 'увійдіть знову',
  'server_unavailable' => 'сервер недоступний, перевірте адресу та мережу',
  'storage_failed' => 'не вдалося зберегти дані на цьому пристрої',
  'internal_error' => 'помилка сервера, спробуйте пізніше',
  // Підключення пристрою
  'pairing_not_found' => 'код неправильний або вже не діє',
  'device_not_found' => 'цей пристрій уже видалено',
  // Пульт
  'timeout' => 'немає відповіді',
  'expired' => 'команда запізнилася, спробуйте ще раз',
  'device_offline' => 'ПК не підключений',
  'invalid_data' || 'invalid_action' => 'неправильні дані',
  'open_url_failed' => 'не вдалося відкрити сайт',
  'key_press_failed' => 'не вдалося натиснути клавішу',
  'xdotool_missing' => 'на ПК не встановлено xdotool',
  'wayland_unsupported' =>
    'у сеансі Wayland слайдами керувати не можна, увійдіть у сеанс X11',
  'playerctl_missing' => 'на ПК не встановлено playerctl',
  'wpctl_missing' => 'на ПК не встановлено wpctl',
  'sound_failed' => 'не вдалося змінити гучність',
  'media_failed' => 'на ПК немає програми, яка зараз грає',
  _ => code,
};
