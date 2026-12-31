module MailNova
  # The sessions of the Academy one may tell anybody about: those to come,
  # announced or open to registration.
  class Agenda
    MAX = 40
    ANNOUNCED = %w[published confirmed].freeze

    def initialize(hub)
      @hub = hub
    end

    def to_s
      rows = sessions
      return "Agenda de l'Academy : aucune activité annoncée." if rows.empty?

      "Agenda de l'Academy, aujourd'hui #{I18n.l(Date.current, format: :long)} :\n#{rows.join("\n")}"
    end

    private

    def sessions
      projects = @hub.projects.active.where(kind: "academy").where.not(academy_status: %w[cancelled done]).includes(:training_type, :training_location).to_a
      Project.preload_academy_session_bounds(projects)
      lists = Recording.active.where(recordable_type: "ParticipantList", bucket_type: "Project", bucket_id: projects.map(&:id)).preload(:recordable)
                       .to_h { |r| [ r.bucket_id, r.recordable ] }
      projects.reject(&:academy_sessions_past?).sort_by { |p| p.academy_first_day || Date.new(9999) }
              .filter_map { |p| line(p, lists[p.id]) }.first(MAX)
    end

    def line(project, list)
      open = list&.registration_open?
      return unless open || project.academy_status.in?(ANNOUNCED)

      [ "- #{project.name}", dates(project), project.training_location&.name, *prices(list), seats(list),
        (open && list.registration_token.present? ? "inscription : #{address(list)}" : "inscriptions fermées") ].compact_blank.join(" ; ")
    end

    def dates(project)
      first, last = project.academy_first_day, project.academy_last_day
      return "dates pas encore fixées" if first.nil?

      first == last ? I18n.l(first, format: :long) : "du #{I18n.l(first, format: :long)} au #{I18n.l(last, format: :long)}"
    end

    def prices(list) = list ? list.categories.map { |c| "#{c.label} #{euros(c.price_cents)}" } : []
    def euros(cents) = "#{(cents % 100).zero? ? cents / 100 : format('%.2f', cents / 100.0).tr('.', ',')} €"

    def seats(list)
      return if list.nil?
      return "complet" if list.sold_out?

      "#{list.seats_left} places libres" if list.seats_left
    end

    def address(list) = Rails.application.routes.url_helpers.public_registration_url(list.registration_token, **ActionMailer::Base.default_url_options)
  end
end
