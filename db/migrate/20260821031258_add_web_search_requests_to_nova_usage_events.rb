# ISC-624 — Nova a le web sans restriction ; le coût reste tracé. Anthropic
# facture la RECHERCHE web à la requête (et non au token) : on la compte ici,
# à côté des tokens, pour qu'Adminland → Nova continue de dire la vérité sur ce
# que Nova coûte. `web_fetch`, lui, est sans surcoût — rien à stocker pour lui.
class AddWebSearchRequestsToNovaUsageEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :nova_usage_events, :web_search_requests, :integer, default: 0, null: false
  end
end
