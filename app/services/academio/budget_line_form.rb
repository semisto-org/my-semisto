module Academio
  # Adds, corrects or removes ONE planned cost of a session, from its « Budget »
  # tab. The line lives among those of the price calculator: a session that still
  # follows its type's cost model gets its own copy at the first change.
  class BudgetLineForm
    FIELDS = %i[label per quantity unit_euros category supplier supplier_contact_id due_on].freeze
    AMOUNT = /\A\d+(\.\d{1,4})?\z/

    attr_reader :errors, :line

    def initialize(activity)
      @activity = activity
      @errors = {}
    end

    def create(attributes)
      change do |estimate|
        @line = PriceEstimate::Line.new(id: PriceEstimate.new_line_id, kind: "other", per: "session", quantity: 1.to_d, unit_cents: 0,
                                        added_on: Date.current)
        next false unless assign(attributes)

        # An empty preset of the calculator with the same name takes the amount.
        empty = estimate.lines.index { |l| l.total_cents.zero? && l.label.casecmp?(@line.label) }
        if empty
          @line.id = estimate.lines[empty].id
          @line.kind = estimate.lines[empty].kind
          estimate.lines[empty] = @line
        else
          estimate.lines << @line
        end
      end
    end

    def update(id, attributes)
      change do |estimate|
        @line = estimate.lines.find { |l| l.id == id } or raise ActiveRecord::RecordNotFound
        assign(attributes)
      end
    end

    # Its real expenses stay in Administratif; in the budget they become unplanned.
    def destroy(id)
      change do |estimate|
        @line = estimate.lines.find { |l| l.id == id } or raise ActiveRecord::RecordNotFound
        estimate.lines.delete(@line)
        ExpenseAllocation.where(project_id: @activity.id, budget_line_id: id).update_all(budget_line_id: nil, updated_at: Time.current)
      end
    end

    private

    # Under lock: two people adding a cost at the same time both keep theirs.
    def change
      @activity.with_lock do
        estimate = @activity.price_estimate_view
        next false unless yield(estimate)

        @activity.update!(price_estimate: estimate.to_h)
        true
      end
    end

    def assign(attributes)
      a = attributes.to_h.symbolize_keys.slice(*FIELDS)
      if a.key?(:label) || @line.label.blank?
        @line.label = a[:label].to_s.squish.first(120)
        error(:label) if @line.label.blank?
      end
      if a.key?(:per)
        PriceEstimate::PER.include?(a[:per]) ? @line.per = a[:per] : error(:per)
      end
      number(a, :quantity) { |n| @line.quantity = n }
      number(a, :unit_euros) { |n| @line.unit_cents = (n * 100).round.to_i }
      error(:unit_euros) if !@errors.key?(:unit_euros) && @line.unit_cents.zero?
      @line.category = a[:category].to_s.squish.first(120).presence if a.key?(:category)
      if a.key?(:supplier)
        name = a[:supplier].to_s.squish.first(200).presence
        @line.supplier_contact_id = nil if name != @line.supplier
        @line.supplier = name
      end
      assign_contact(a[:supplier_contact_id]) if a.key?(:supplier_contact_id)
      assign_date(a[:due_on]) if a.key?(:due_on)
      @errors.empty?
    end

    # An unreadable amount is refused, never read as 0.
    def number(attributes, field)
      return unless attributes.key?(field)

      text = attributes[field].to_s.gsub(/[[:space:]]/, "").tr(",", ".")
      value = text.to_d if text.match?(AMOUNT)
      value&.positive? && value < 1_000_000 ? yield(value) : error(field)
    end

    # A contact of this hub only; its name is what the screen shows.
    def assign_contact(id)
      return @line.supplier_contact_id = nil if id.blank?

      contact = @activity.hub.contacts.find(id)
      @line.supplier_contact_id = contact.id
      @line.supplier = contact.display_name.to_s.first(200)
    end

    def assign_date(value)
      @line.due_on = value.present? ? Date.iso8601(value.to_s) : nil
    rescue Date::Error
      error(:due_on)
    end

    def error(field) = @errors[field] = I18n.t("session_budget.errors.#{field}")
  end
end
