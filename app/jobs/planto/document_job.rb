# ISC-1504 — une documentation à la fois, pour toute l'instance : PFAF et
# Wikipédia sont des biens communs, un lot de 200 fiches ne doit pas les marteler.
class Planto::DocumentJob < ApplicationJob
  queue_as :default
  limits_concurrency key: ->(*) { "planto-documentation" }, to: 1, duration: 15.minutes

  def perform(documentation_id)
    documentation = Plant::Documentation.find_by(id: documentation_id) or return
    return unless documentation.status == "queued"

    Planto::Documenter.new(documentation).run
  end
end
