# frozen_string_literal: true

# Конфигурация звуков игры Survive.
# События игры маппятся на конкретные файлы звуков.
# Файлы находятся в assets/sounds/

module SoundConfig
  # Маппинг игровых событий на имена файлов звуков
  EVENT_MAP = {
    # UI
    button_click: '506054__mellau__button-click-1',
    button_hover: 'button_hover',

    # Атмосфера / окружение
    ambience_forest: '564436__fester993__forest-ambience-1',
    ambience_forest_night: '662095__dokuta_gerovv__amb_forest_night',
    ambience_rain: '321176__inspectorj__ambience-rain-moderate-a',

    # Зомби
    mob_zombie_walk: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    mob_zombie_hurt: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    mob_zombie_attack: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    mob_zombie_death: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',

    # Скелет
    mob_skeleton_walk: '420253__redroxpeterpepper__step-skeleton-2',
    mob_skeleton_hurt: '420253__redroxpeterpepper__step-skeleton-2',
    mob_skeleton_attack: '420253__redroxpeterpepper__step-skeleton-2',
    mob_skeleton_death: '420253__redroxpeterpepper__step-skeleton-2',

    # Паук
    mob_spider_walk: '672710__kongg__spider-attack',
    mob_spider_hurt: '672710__kongg__spider-attack',
    mob_spider_attack: '672710__kongg__spider-attack',
    mob_spider_death: '672710__kongg__spider-attack',

    # Вампир
    mob_vampire_walk: '474427__nebulo9__vampire',
    mob_vampire_hurt: '474427__nebulo9__vampire',
    mob_vampire_attack: '474427__nebulo9__vampire',
    mob_vampire_death: '474427__nebulo9__vampire',

    # Животное / овца (kind: 'animal')
    mob_animal_walk: '710300__michaelperfect__sheep-baaing-5-norwegian-sheep-expressing-itself-concisely',
    mob_animal_hurt: '710300__michaelperfect__sheep-baaing-5-norwegian-sheep-expressing-itself-concisely',
    mob_animal_attack: '710300__michaelperfect__sheep-baaing-5-norwegian-sheep-expressing-itself-concisely',
    mob_animal_death: '710300__michaelperfect__sheep-baaing-5-norwegian-sheep-expressing-itself-concisely',

    # Корова (то же животное, свой голос). Freesound 546481, CC0.
    mob_cow_walk: '546481__invertedturtle__cow-moo',
    mob_cow_hurt: '546481__invertedturtle__cow-moo',
    mob_cow_death: '546481__invertedturtle__cow-moo',

    # Игрок — атака / добыча (используют общие звуки)
    player_attack: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    player_attack_axe: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    player_attack_pickaxe: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    player_mine_stone: '420253__redroxpeterpepper__step-skeleton-2',
    player_mine_tree: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    player_harvest_bush: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy',
    player_craft: '533165__umnachtung__zombiemonster-roars-growls-grunts-devouring-sounds-juicy'
  }.freeze

  # Усиление для тихих записей (линейный множитель к громкости)
  EVENT_GAIN = {
    ambience_forest: 48.0,
    ambience_forest_night: 4.3,
    ambience_rain: 3.6
  }.freeze

  # Получить звук по событию (имя файла без расширения)
  def self.sound_for_event(event)
    EVENT_MAP[event.to_sym]
  end

  # Получить усиление для события
  def self.gain_for_event(event)
    EVENT_GAIN.fetch(event.to_sym, 1.0)
  end

  # Получить все доступные звуки
  def self.available_sounds
    EVENT_MAP.values
  end
end
