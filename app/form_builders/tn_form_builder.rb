# Le système de formulaires Terranova (« Humus & Prune ») — un FormBuilder qui rend
# la même structure de champ partout : label chaud en bas-de-casse, contrôle de la
# charte (.input/.select/.textarea/.checkbox), hint discret, **erreur inline** sous le
# champ (aria-invalid + aria-describedby). Une méthode par intention, un bouton
# primaire par formulaire. S'invoque via `tn_form_with` (helpers/forms_helper.rb).
#
#   <%= tn_form_with model: @lieu, url: … do |f| %>
#     <%= f.text_row :name, label: t("…"), hint: t("…") %>
#     <%= f.select_row :training_type_id, choices, include_blank: t("…") %>
#     <%= f.check_row :has_accommodation, label: t("…") %>
#     <%= f.actions do %><%= f.submit t("…") %><% end %>
#   <% end %>
#
# Doc de direction : docs/design-direction-basecamp.md § « Le système de formulaires ».
# Structure épinglée par test/helpers/tn_form_builder_test.rb.
class TnFormBuilder < ActionView::Helpers::FormBuilder
  # ── Champs texte & apparentés ────────────────────────────────────────────
  %i[text email url password number date time datetime_local telephone].each do |kind|
    define_method(:"#{kind}_row") do |method, label: nil, hint: nil, size: :md, **options|
      field_row(method, label:, hint:) do |aria|
        public_send(:"#{kind}_field", method, **control_options(method, options, input_class(size), aria))
      end
    end
  end

  def textarea_row(method, label: nil, hint: nil, rows: 3, **options)
    field_row(method, label:, hint:) do |aria|
      text_area(method, **control_options(method, options.merge(rows: rows), "textarea", aria))
    end
  end

  # ── Texte riche — l'éditeur partagé dans la structure de champ. ─────────────
  # Règle produit (Michael, 2026-07-07) : tout contenu libre s'édite en éditeur
  # riche, jamais en textarea nu — le HTML importé du legacy doit se rendre, pas
  # s'afficher en code. Depuis #730, l'éditeur est Lexxy via `shared/_rich_editor`
  # (le SEUL endroit qui compose barre + éditeur) — plus un Trix nu. Les seules
  # exceptions restent les champs-listes machine-parsés (une entrée par ligne)
  # et les cellules du tableur Planto.
  def rich_text_row(method, label: nil, hint: nil, **options)
    field_row(method, label:, hint:) do |_aria|
      @template.render "shared/rich_editor", form: self, method: method,
                       placeholder: options[:placeholder], testid: options.dig(:data, :testid),
                       mentions: options.fetch(:mentions, true)
    end
  end

  # ── Date + heure — deux contrôles natifs (date, heure) sous un même label. ──
  # Remplace `datetime-local` (rendu US mm/dd/yyyy + AM/PM) sur tout le produit
  # (#252). Poste `<attr>_date` + `<attr>_time`, recombinés côté contrôleur par
  # ApplicationController#combine_date_time! avant le `permit`. L'heure est
  # facultative (événement « toute la journée ») — défaut 00:00 côté serveur.
  def date_time_row(method, label: nil, hint: nil, value: nil, required: false, size: :md, **options)
    error = error_message(method)
    aria  = aria_for(method, hint: hint, error: error)
    value = @object.public_send(method) if value.nil? && @object.respond_to?(method)
    date_id = "#{sanitized_object_name}_#{method}_date"
    shared = { "aria-invalid": aria[:invalid], "aria-describedby": aria[:describedby] }.compact_blank

    body = @template.label_tag(date_id, label || default_label(method), class: "field-label")
    body += @template.tag.div(class: "flex flex-wrap items-center gap-2") do
      @template.date_field_tag("#{object_name}[#{method}_date]", value&.strftime("%Y-%m-%d"),
            id: date_id, required: required, class: [ input_class(size), options[:date_class] ].compact.join(" "),
            "aria-label": @template.t("ui.forms_date"), **shared) +
        @template.time_field_tag("#{object_name}[#{method}_time]", value&.strftime("%H:%M"),
              id: "#{sanitized_object_name}_#{method}_time", class: [ input_class(size), options[:time_class] ].compact.join(" "),
              "aria-label": @template.t("ui.forms_time"), **shared)
    end
    body += @template.tag.p(hint, class: "field-hint", id: hint_id(method)) if hint
    body += @template.tag.p(error, class: "field-error", id: error_id(method)) if error
    @template.tag.div(body, class: "field")
  end

  # ── Select (choices = paires [libellé, valeur] ou options_for_select) ───
  def select_row(method, choices, label: nil, hint: nil, size: :md, include_blank: nil, multiple: false, **html_options)
    field_row(method, label:, hint:) do |aria|
      select(method, choices, { include_blank: include_blank },
             **control_options(method, html_options.merge(multiple: multiple), select_class(size), aria))
    end
  end

  # ── Case à cocher — label à droite, cliquable en entier ─────────────────
  def check_row(method, label: nil, hint: nil, **options)
    error = error_message(method)
    body = @template.label_tag(nil, class: "field-check") {
      check_box(method, **options.merge(class: [ "checkbox", options[:class] ].compact.join(" "))) +
        @template.tag.span(label || default_label(method))
    }
    body += @template.tag.p(hint, class: "field-hint") if hint
    body += @template.tag.p(error, class: "field-error") if error
    @template.tag.div(body, class: "field")
  end

  # ── Pied de formulaire : les actions, un seul primaire ──────────────────
  def actions(&block)
    @template.tag.div(@template.capture(&block), class: "form-actions")
  end

  def fieldset(legend:, hint: nil, **options, &block)
    inner = @template.tag.legend(legend, class: "fieldset-legend")
    inner += @template.tag.p(hint, class: "field-hint mb-3") if hint
    inner += @template.capture(&block)
    @template.content_tag(:fieldset, inner, class: [ "fieldset", options[:class] ].compact.join(" "),
                          data: options[:data])
  end

  # Le bouton d'envoi est primaire par défaut — la pilule pleine de la charte.
  def submit(value = nil, **options)
    super(value, **options.reverse_merge(class: "btn btn-primary"))
  end

  private

  # Un champ = <div class="field"> label + contrôle + hint + erreur </div>.
  def field_row(method, label:, hint:)
    error = error_message(method)
    aria = aria_for(method, hint: hint, error: error)
    body = @template.label_tag(field_id(method), label || default_label(method), class: "field-label")
    body += yield(aria)
    body += @template.tag.p(hint, class: "field-hint", id: hint_id(method)) if hint
    body += @template.tag.p(error, class: "field-error", id: error_id(method)) if error
    @template.tag.div(body, class: "field")
  end

  def control_options(method, options, base_class, aria)
    options.merge(
      class: [ base_class, options[:class] ].compact.join(" "),
      "aria-invalid": aria[:invalid],
      "aria-describedby": aria[:describedby]
    ).compact_blank
  end

  def input_class(size)  = size == :sm ? "input-sm"  : "input"
  def select_class(size) = size == :sm ? "select-sm" : "select"

  def default_label(method)
    return @object.class.human_attribute_name(method) if @object.respond_to?(:class) && @object.class.respond_to?(:human_attribute_name)
    method.to_s.humanize
  end

  def error_message(method)
    return nil unless @object.respond_to?(:errors)
    messages = @object.errors.full_messages_for(method)
    messages.presence&.to_sentence
  end

  def aria_for(method, hint:, error:)
    describedby = [ (hint_id(method) if hint), (error_id(method) if error) ].compact.join(" ")
    { invalid: error ? "true" : nil, describedby: describedby.presence }
  end

  # Sans modèle (tn_form_with url: seul), object_name est vide et Rails donne aux
  # contrôles l'id nu du champ ("kind") — le préfixe "_" casserait l'association
  # label↔contrôle. hint/error dérivent de field_id pour rester alignés en ARIA.
  def field_id(method) = [ sanitized_object_name.presence, method ].compact.join("_")
  def hint_id(method)  = "#{field_id(method)}_hint"
  def error_id(method) = "#{field_id(method)}_error"

  def sanitized_object_name
    object_name.to_s.gsub(/\]\[|[^-a-zA-Z0-9:.]/, "_").delete_suffix("_")
  end
end
