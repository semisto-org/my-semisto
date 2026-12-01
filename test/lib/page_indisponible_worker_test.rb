require "test_helper"
require "open3"

# La page « indisponible » vit dans un Worker Cloudflare (cloudflare/page-indisponible/),
# hors de Rails : ses tests sont en JavaScript. On les joue ici pour qu'ils
# tournent avec la suite au lieu de pourrir dans un coin.
class PageIndisponibleWorkerTest < ActiveSupport::TestCase
  test "les tests node du Worker passent" do
    skip "node introuvable" unless system("node --version", out: File::NULL, err: File::NULL)

    sortie, statut = Open3.capture2e("node", "--test", Rails.root.join("cloudflare/page-indisponible/worker.test.mjs").to_s)
    assert statut.success?, sortie
  end
end
