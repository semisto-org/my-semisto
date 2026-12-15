class ParticipantList < ApplicationRecord
  include Recordable

  # Academio — inscription publique. Jeton d'un chemin d'ÉCRITURE dédié
  # (/registration/:token), sans lien avec le viewer public en lecture seule.
  has_secure_token :registration_token

  # L'activité (Project kind:academy) et le hub, via le Recording de la liste.
  def activity = recording&.bucket
  def hub = activity&.hub

  # Tarifs et packs de l'activité (recordables enfants de la liste).
  def category_recordings
    recording ? recording.children.where(recordable_type: "ParticipantCategory").active.includes(:recordable) : Recording.none
  end

  def pack_recordings
    recording ? recording.children.where(recordable_type: "TrainingPack").active.includes(:recordable) : Recording.none
  end

  def categories = category_recordings.map(&:recordable).sort_by { |c| [ c.position.to_i, c.id ] }
  def packs = pack_recordings.map(&:recordable)

  # LE PRIX DE LA FORMATION (#tarifs, 2026-10-07). Une formation a UN prix de base
  # — prix, acompte éventuel — que règle « Réglages de la formation », et des packs
  # pour venir à plusieurs. Ce prix EST le premier tarif de la liste : c'est lui que
  # facturent le formulaire public, `Participant#expected_cents`, les codes promo et
  # les packs (« au lieu de 2 × 980 € »). Le prix posé sur le projet
  # (`projects.price_cents`) ne l'était jamais : deux saisies, une seule lue.
  #
  # Les autres tarifs (Enfant, bourse…) restent possibles — quelques formations en
  # portent — mais se règlent à côté du prix, comme une exception.
  def base_category = categories.first
  def other_categories = categories.drop(1)

  # Les champs du prix de base que les Réglages et l'API laissent écrire.
  BASE_PRICE_FIELDS = %i[price_euros deposit_euros price_label].freeze

  # Écrit le prix de base. ON N'ÉCRIT QUE CE QUI A ÉTÉ ENVOYÉ (#975). Sans tarif
  # encore, on en pose un — sauf si rien de payant n'a été saisi : enregistrer les
  # réglages d'une formation gratuite ne doit pas inventer un tarif à 0 €.
  def update_base_price!(attributes, creator:)
    attrs = attributes.to_h.symbolize_keys.slice(*BASE_PRICE_FIELDS)
    return if attrs.empty?

    tariff = attrs.slice(:price_euros, :deposit_euros)
    tariff[:label] = attrs[:price_label].to_s.strip if attrs[:price_label].present?

    if (base = base_category)
      base.update_tariff!(tariff)
    elsif tariff.values_at(:price_euros, :deposit_euros).any? { |v| v.to_s.tr(",", ".").to_d.positive? }
      tariff[:label] ||= I18n.t("training.price.default_label")
      ParticipantCategory.add_to!(recording, creator: creator, attributes: tariff)
    end
  end

  # Public form: mode « open », activity not cancelled (#995), and its last day
  # is still today or later. A past activity must not keep taking registrations.
  def registration_open?
    a = activity
    a&.academy? && a.registration_mode == "open" && !a.academy_cancelled? && !a.academy_sessions_past?
  end

  # COMPLET (2026-11-27, Michael). Les quotas des tarifs étaient le seul garde du
  # formulaire public : les PLACES de la session (`Project#max_participants`, celles
  # qu'annonce la liste Academy « 10 / 9 complet ») n'y étaient jamais lues, si bien
  # qu'une session pleine gardait son formulaire et prenait une inscription de plus.
  #
  # Le compte est celui que voit l'équipe : toute inscription vivante
  # (inscrite ou confirmée, pas annulée, pas à la corbeille), payée ou non. Une
  # inscription restée sans acompte se libère par une annulation, geste de la
  # coordination, pas par un délai qui rouvrirait le formulaire en silence.
  def capacity
    places = activity&.max_participants.to_i
    places.positive? ? places : nil
  end

  def enrolled_count
    return 0 unless activity

    Recording.active
             .where(recordable_type: "Participant", bucket_id: activity.id)
             .joins("JOIN participants p ON p.id = recordings.recordable_id")
             .where(p: { status: Academio::SeatCounts::ENROLLED_STATUSES })
             .count
  end

  # Places encore libres dans la session, nil = illimité.
  def seats_left = capacity && [ capacity - enrolled_count, 0 ].max

  # Plus rien à vendre : la session est pleine, ou chaque tarif et chaque pack
  # proposé est à court de places.
  def sold_out?
    return true if capacity && seats_left.zero?

    options = categories.map { |c| !c.full? } + packs.map { |p| pack_available?(p) }
    !options.empty? && options.none?
  end

  # Un pack peut partir si chacun des tarifs qu'il regroupe a assez de places
  # pour les personnes qu'il couvre (quota compté par personne).
  def pack_available?(pack)
    pack.expanded_categories.tally.all? { |cat, needed| cat.spots_left.nil? || cat.spots_left >= needed }
  end

  # Génère le jeton s'il manque (listes créées avant l'ajout de la colonne).
  def ensure_registration_token!
    regenerate_registration_token if registration_token.blank?
    registration_token
  end
end
