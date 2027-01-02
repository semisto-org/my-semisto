module Academio
  # 2026-10-28 (Michael) — LE FORMULAIRE « NOUVELLE ACTIVITÉ » d'Academy.
  #
  # « Ajouter une activité » ouvrait le formulaire générique d'un projet (un nom,
  # des outils à cocher) : la session naissait vide, et tout ce qui la décrit —
  # dates, lieu, animateur·rices, prix, places — se réglait ensuite, écran par
  # écran. Ce formulaire pose tout en une fois, d'après le type choisi, puis
  # lance le workflow du type si on le demande.
  #
  # Rien de neuf dans le modèle : la session reste un projet `kind: academy` ;
  # chaque journée devient une séance (ScheduleEntry) de son Calendrier, comme
  # le fait le choix d'une proposition Experience (ExperienceProposal#select!).
  class NewSession
    include ActiveModel::Model
    include ActiveModel::Attributes

    DEFAULT_START = "09:00"
    DEFAULT_END = "17:00"
    # Durcissement : une session d'au plus 60 journées. Au-delà, ce n'est plus
    # une saisie mais une rafale (60 séances, 60 événements d'agenda).
    MAX_DAYS = 60

    attribute :training_type_id, :integer
    attribute :name, :string
    attribute :training_location_id, :integer
    attribute :price_euros, :string
    attribute :deposit_euros, :string
    attribute :vat_rate, :string
    attribute :max_participants, :integer
    attribute :registration_mode, :string, default: "open"
    attribute :requires_accommodation, :boolean, default: false
    attribute :start_workflow, :boolean, default: true
    attr_reader :hub, :days, :facilitator_ids

    validates :name, presence: true
    validates :training_type, presence: true
    validates :registration_mode, inclusion: { in: Project::REGISTRATION_MODES }
    validate :days_are_valid
    validate :not_too_many_days
    validate :vat_rate_is_a_rate

    def initialize(hub:, **attributes)
      @hub = hub
      @days = []
      @facilitator_ids = []
      super(**attributes)
    end

    # Le formulaire d'un type : pré-rempli de son gabarit (animateur·rices,
    # premier tarif, places du lieu) et d'une première journée vide.
    def self.for_type(hub, type)
      base = type&.default_categories&.first || {}
      # Sans tarif par défaut, le prix que donne le modèle de coûts du type
      # (calcul du prix, 2026-11-04). Toutes les activités sont à 21 % de TVA.
      # Un type sans tarif NI modèle de coûts n'a pas de prix à proposer : le
      # champ reste vide (2026-12-01, une erreur 500 : le `&&` rendait `false`).
      price_cents = base[:price_cents].to_i.positive? ? base[:price_cents] : (PriceEstimate.for_type(type).price_incl_vat_cents if type&.cost_model.present?)
      new(hub: hub, training_type_id: type&.id, name: type&.name,
          price_euros: euros(price_cents), deposit_euros: euros(base[:deposit_cents]),
          vat_rate: PriceEstimate::DEFAULT_VAT.to_s,
          max_participants: base[:max_spots] || (type&.cost_model.presence && type.cost_model["participants"])).tap do |form|
        form.facilitator_ids = type&.trainer_ids
        form.days = [ { "date" => "", "starts" => DEFAULT_START, "ends" => DEFAULT_END } ]
      end
    end

    def self.euros(cents) = cents.to_i.positive? ? format("%.2f", cents.to_i / 100.0).sub(/\.00\z/, "") : nil

    def training_type
      @training_type ||= hub.training_types.find_by(id: training_type_id) if training_type_id
    end

    def training_location = training_location_id && hub.training_locations.find_by(id: training_location_id)

    # Seuls des contacts DU HUB animent : un id d'un autre hub (ou inconnu) est
    # écarté ici, pour l'écran v1 comme pour tout appelant du formulaire.
    def facilitator_ids=(ids)
      ids = Array(ids).reject(&:blank?).map(&:to_i).uniq
      known = ids.empty? ? [] : hub.contacts.where(id: ids).pluck(:id)
      @facilitator_ids = ids & known
    end

    # Les journées arrivent en rangées { date, starts, ends } ; une rangée sans
    # date est ignorée (on peut créer la session avant d'en fixer les dates).
    def days=(rows)
      rows = rows.values if rows.respond_to?(:values) && !rows.is_a?(Array)
      @days = Array(rows).map { |r| r.to_h.stringify_keys.slice("date", "starts", "ends") }
    end

    def dated_days = days.select { |d| d["date"].present? }

    def workflow_steps_count = training_type ? training_type.workflow_steps.count : 0

    # Crée la session. Rend le projet, ou nil (erreurs sur le formulaire).
    # A block completes the project in the same transaction, before its workflow starts.
    def save(creator:)
      return nil unless valid?

      project = nil
      Project.transaction do
        project = create_project!(creator)
        create_class_sessions!(project, creator)
        yield project if block_given?
      end
      Academio::SessionWorkflow.start!(project) if start_workflow && workflow_steps_count.positive?
      project
    rescue ActiveRecord::RecordInvalid => e
      e.record.errors.full_messages.each { |m| errors.add(:base, m) }
      nil
    end

    private

    def create_project!(creator)
      slots = class_session_times
      project = hub.projects.create!(
        name: name.strip, kind: "academy", academy_status: "planned", creator: creator,
        training_type: training_type, training_location: training_location,
        facilitator_ids: facilitator_ids, max_participants: max_participants.to_i,
        registration_mode: registration_mode, requires_accommodation: requires_accommodation,
        vat_rate: vat_rate.to_s.tr(",", ".").presence || PriceEstimate::DEFAULT_VAT,
        starts_on: slots.first&.first&.to_date, ends_on: slots.last&.last&.to_date
      )
      project.project_memberships.find_or_create_by!(user: creator)
      # Les outils d'un projet neuf, comme le picker coché par défaut.
      (Project.default_tools(hub) - project.tools.pluck(:kind)).each { |kind| project.install_tool!(kind: kind, creator: creator) }
      list = project.participant_list_root(creator: creator)
      project.apply_template!(creator: creator)
      # Les animateur·rices choisis ici priment sur ceux du gabarit (que
      # `apply_template!` ne pose que sur une liste vide).
      project.update!(facilitator_ids: facilitator_ids)
      list.recordable.update_base_price!({ price_euros: price_euros.to_s, deposit_euros: deposit_euros.to_s }, creator: creator)
      project
    end

    def create_class_sessions!(project, creator)
      schedule = project.schedule_root!(creator: creator)
      class_session_times.each do |starts_at, ends_at|
        Recording.compose!(bucket: project, creator: creator, parent: schedule,
                           recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: false,
                                                         location: training_location&.name, facilitator_ids: facilitator_ids),
                           title: project.name)
      end
    end

    def class_session_times
      @class_session_times ||= dated_days.map do |d|
        date = Date.iso8601(d["date"])
        [ at(date, d["starts"].presence || DEFAULT_START), at(date, d["ends"].presence || DEFAULT_END) ]
      end.sort_by(&:first)
    end

    def at(date, hhmm)
      h, m = hhmm.to_s.split(":").map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, h, m)
    end

    def not_too_many_days
      return if dated_days.size <= MAX_DAYS

      errors.add(:base, I18n.t("academio.session_form.errors.too_many_days", max: MAX_DAYS))
    end

    # Un taux de TVA en pour cent, de 0 à 100 ; vide = le taux par défaut.
    def vat_rate_is_a_rate
      raw = vat_rate.to_s.strip.tr(",", ".")
      return if raw.empty?

      rate = Float(raw, exception: false)
      errors.add(:base, I18n.t("academio.session_form.errors.bad_vat_rate")) unless rate&.between?(0, 100)
    end

    def days_are_valid
      class_session_times.each do |starts_at, ends_at|
        errors.add(:base, I18n.t("academio.session_form.errors.end_before_start", date: I18n.l(starts_at.to_date, format: :long))) if ends_at <= starts_at
      end
    rescue Date::Error, ArgumentError
      errors.add(:base, I18n.t("academio.session_form.errors.bad_date"))
    end
  end
end
