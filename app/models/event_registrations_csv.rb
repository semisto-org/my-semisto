require "csv"

# 2026-11-27 (Michael) — l'export CSV des inscriptions d'un événement : une
# ligne par inscription active, les champs de base, les réponses aux champs
# personnalisés et la présence pointée (Oui, Excusé·e ou vide). Séparateur « ; » et BOM UTF-8 : il
# s'ouvre tel quel dans Excel ou Numbers en français. Chaque cellule passe par
# `CelluleCsv.sans_formule` : une réponse du formulaire PUBLIC ne devient jamais
# une formule dans le tableur de l'équipe.
class EventRegistrationsCsv
  def initialize(form)
    @form = form
  end

  def to_s
    t = ->(k) { I18n.t("event_registrations.csv.#{k}") }
    "﻿" + CSV.generate(col_sep: ";") do |csv|
      csv << [ t[:first_name], t[:last_name], t[:email], t[:phone], *@form.fields.map { |f| f["label"] },
               t[:registered_at], t[:checked_in] ].map { _1 && CelluleCsv.sans_formule(_1) }
      @form.active_registrations.order(:last_name, :first_name, :id).each do |reg|
        csv << [ reg.first_name, reg.last_name, reg.email, reg.phone, *@form.fields.map { |f| reg.answer_text(f) },
                 I18n.l(reg.created_at, format: "%d/%m/%Y %H:%M"), { "present" => t[:yes], "excused" => t[:excused] }[reg.attendance].to_s ]
                 .map { _1 && CelluleCsv.sans_formule(_1) }
      end
    end
  end
end
