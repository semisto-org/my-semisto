# frozen_string_literal: true

class SentryScrubber
  class << self
    def call(event, _hint)
      filter_event_request_data(event)
      filter_event_attribute(event, :extra)
      filter_event_attribute(event, :contexts)

      event
    end

    private

    def filter
      ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    end

    def filter_event_request_data(event)
      request = event.respond_to?(:request) ? event.request : nil
      return unless request&.respond_to?(:data)

      request.data = filtered(request.data) if request.respond_to?(:data=)
    end

    def filter_event_attribute(event, attribute)
      return unless event.respond_to?(attribute)

      writer = :"#{attribute}="
      event.public_send(writer, filtered(event.public_send(attribute))) if event.respond_to?(writer)
    end

    def filtered(value)
      return value if value.nil?

      filter.filter(value)
    end
  end
end
