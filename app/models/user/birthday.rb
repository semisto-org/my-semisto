# 2026-10-28 (Michael) — la date d'anniversaire d'un membre : un JOUR et un MOIS,
# jamais d'année. Elle se saisit dans « Mon compte » et se fête sur le
# calendrier du hub (`CalendarController#index`).
#
# Les deux champs vont ensemble : un jour sans mois (ou l'inverse) n'est pas une
# date, il est refusé plutôt que gardé à moitié. Le 29 février est une date
# valide ; les années non bissextiles, il se fête le 28 (`#birthday_in`).
module User::Birthday
  extend ActiveSupport::Concern

  included do
    validates :birthday_day, numericality: { only_integer: true, in: 1..31 }, allow_nil: true
    validates :birthday_month, numericality: { only_integer: true, in: 1..12 }, allow_nil: true
    validate :birthday_is_a_real_day
  end

  class_methods do
    # Les anniversaires qui tombent dans `range` (des Date), parmi `users` :
    # `{ Date => [User, …] }`, chaque jour trié par prénom. Une plage qui
    # enjambe le Nouvel An (la grille de décembre finit en janvier) est lue
    # année par année.
    def birthdays_by_day(users, range)
      users.where.not(birthday_day: nil).where.not(birthday_month: nil)
           .flat_map { |u| range.first.year.upto(range.last.year).map { |y| [ u.birthday_in(y), u ] } }
           .select { |date, _| range.cover?(date) }
           .group_by(&:first)
           .transform_values { |pairs| pairs.map(&:last).sort_by { |u| u.display_name.to_s.downcase } }
    end
  end

  def birthday? = birthday_day.present? && birthday_month.present?

  # Le jour où l'on fête l'anniversaire en `year`. Le 29 février tombe le 28
  # les années non bissextiles : la veille, toujours dans le mois de naissance.
  def birthday_in(year)
    return unless birthday?
    return Date.new(year, 2, 28) if birthday_month == 2 && birthday_day == 29 && !Date.leap?(year)

    Date.new(year, birthday_month, birthday_day)
  end

  private

  def birthday_is_a_real_day
    return if birthday_day.nil? && birthday_month.nil?
    return errors.add(:birthday_month, :blank) if birthday_month.nil?
    return errors.add(:birthday_day, :blank) if birthday_day.nil?
    return if errors.include?(:birthday_day) || errors.include?(:birthday_month)

    # 2000 est bissextile : c'est l'année qui accepte le 29 février.
    errors.add(:birthday_day, :invalid) unless Date.valid_date?(2000, birthday_month, birthday_day)
  end
end
