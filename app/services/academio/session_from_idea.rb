module Academio
  # An idea of the notebook becomes an activity: a SESSION (never a type of the
  # catalogue), created by the same service as « Ajouter une activité ». The type
  # brings its template, the answers of the idea take over from it, and the idea
  # keeps its card, now linked to the session: the activity can be done again.
  class SessionFromIdea
    attr_reader :idea, :form

    def initialize(idea, days:, start_workflow: true, training_type_id: nil, announce: false)
      @idea = idea
      @announce = announce
      @form = NewSession.for_type(idea.hub, type_for(training_type_id))
      @form.days = days
      @form.start_workflow = start_workflow
      fill
    end

    def errors = form.errors

    # Returns the project, or nil (errors on the form).
    def save(creator:)
      return refuse("date_missing") if form.days.empty? || form.days.any? { |d| d["date"].blank? }

      form.save(creator: creator) { |project| complete(project) }
    end

    # « Pour qui, et pourquoi », then what people take away: the public text.
    def public_text
      parts = []
      parts << idea.audience.body.to_html if idea.audience.present?
      parts << "<h3>#{ERB::Util.h(I18n.t("idea_card.takeaways_heading"))}</h3>" << idea.takeaways.body.to_html if idea.takeaways.present?
      parts.join
    end

    private

    def type_for(id) = id.present? ? idea.hub.training_types.find_by(id: id) : idea.training_type

    def refuse(key)
      errors.add(:base, I18n.t("idea_card.errors.#{key}"))
      nil
    end

    def fill
      form.name = idea.title
      form.training_location_id = idea.training_location_id
      form.facilitator_ids = idea.facilitator_ids if idea.facilitator_ids.any?
      form.max_participants = idea.max_participants if idea.max_participants
      return unless idea.own_price?

      price = idea.price.selected_price_incl_vat_cents
      form.price_euros = NewSession.euros(price)
      # The deposit of the type only makes sense under the price.
      form.deposit_euros = nil if form.deposit_euros.present? && (form.deposit_euros.to_d * 100) >= price
    end

    def complete(project)
      attributes = { idea_note: idea, announce_to_interested: @announce == true && idea.interest_test.present? }
      attributes[:price_estimate] = PriceEstimate.for_idea(idea).identify_lines.to_h if idea.price_estimate.present?
      attributes[:description] = public_text if public_text.present?
      project.update!(attributes)
      write_program(project)
      idea.update!(stage: "launched", training_type: idea.training_type || form.training_type)
    end

    # The first day of the programme on the first date, and so on; what comes after
    # the last date stays on it rather than being lost.
    def write_program(project)
      dates = form.days.map { |d| Date.iso8601(d["date"]) }.uniq.sort
      idea.program.each do |m|
        project.session_program_items.create!(day: dates[m["day"] - 1] || dates.last, starts: m["starts"], ends: m["ends"], title: m["title"],
                                              details: (ERB::Util.h(m["note"]) if m["note"]))
      end
    end
  end
end
