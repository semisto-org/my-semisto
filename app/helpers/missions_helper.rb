# 2026-11-03 — les libellés des missions des Food Forest Heroes.
module MissionsHelper
  def mission_duration_label(mission)
    kind = t("missions.duration.#{mission.duration_kind}")
    from = mission.starts_on && l(mission.starts_on, format: :long)
    to = mission.ends_on && l(mission.ends_on, format: :long)
    dates = if from && from == to then t("missions.duration.single_day", day: from)
    elsif from && to then t("missions.duration.from_to", from: from, to: to)
    elsif from then t("missions.duration.from", from: from)
    elsif to then t("missions.duration.until", to: to)
    end
    [ kind, dates ].compact.join(", ")
  end

  def mission_location_label(mission)
    return t("missions.location.remote") if mission.remote?
    mission.location ? t("missions.location.on_site_at", location: mission.location) : t("missions.location.on_site")
  end

  def mission_envelope_label(mission)
    return unless mission.hours_envelope
    hours = number_with_precision(mission.hours_envelope, precision: 2, strip_insignificant_zeros: true, locale: :fr)
    t(mission.role? ? "missions.show.envelope_role" : "missions.show.envelope_one_off", hours: hours)
  end

  def mission_number(value)
    number_with_precision(value, precision: 2, strip_insignificant_zeros: true, delimiter: " ", separator: ",")
  end

  # Le projet de la mission, dans l'app (sur l'hôte dédié du portail, l'app
  # vit sur son propre hôte).
  def mission_project_link(project)
    return main_app.project_path(project) unless on_dedicated_host?
    main_app.project_url(project, host: Rails.application.config.action_mailer.default_url_options&.dig(:host) || request.host)
  end

  # La valeur d'un champ numérique : « 120 », « 2.5 ».
  def mission_input_number(value)
    value && number_with_precision(value, precision: 2, strip_insignificant_zeros: true, delimiter: "", separator: ".")
  end

  STATUS_CLASSES = {
    "proposed" => "bg-sky-50 text-sky-800", "open" => "bg-brand-50 text-brand-700",
    "filled" => "bg-amber-50 text-amber-900", "completed" => "bg-emerald-50 text-emerald-800",
    "archived" => "bg-loam-100 text-loam-600"
  }.freeze

  def mission_status_pill(mission)
    tag.span(t("missions.statuses.#{mission.status}"),
             class: "rounded-full px-2 py-0.5 text-xs font-medium #{STATUS_CLASSES[mission.status]}",
             data: { testid: "mission-status" })
  end
end
