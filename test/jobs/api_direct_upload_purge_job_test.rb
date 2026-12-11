require "test_helper"

# Le nettoyage des envois directs jamais rattachés (`ApiDirectUploadPurgeJob`) :
# seuls les blobs réservés par l'API (marqueur `api_upload`), sans pièce, et plus
# vieux que `ApiDirectUpload::UNATTACHED_RETENTION` partent. Un blob récent, un blob
# rattaché et un blob d'ailleurs (sans marqueur) restent.
class ApiDirectUploadPurgeJobTest < ActiveJob::TestCase
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    @hub = hubs(:wallonie)
    @membre = Member.create!(email: "camille.nettoyage@exemple.org", name: "Camille Nettoyage", locale: "fr", portal_enabled: true)
  end

  def reserver!(age:)
    blob = ApiDirectUpload.reserve!(member: @membre, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png", purpose: "member_avatar")
    blob.upload(StringIO.new(PNG))
    blob.update_columns(created_at: age.ago)
    blob
  end

  test "un envoi réservé et jamais rattaché disparaît après la rétention, octets compris" do
    vieux = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.hour)
    cle = vieux.key
    assert_difference -> { ActiveStorage::Blob.count }, -1 do
      ApiDirectUploadPurgeJob.perform_now
    end
    assert_nil ActiveStorage::Blob.find_by(id: vieux.id)
    assert_not ActiveStorage::Blob.service.exist?(cle)
  end

  test "un envoi récent, un envoi rattaché et un blob sans marqueur restent" do
    recent = reserver!(age: 1.hour)
    rattache = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.day)
    @membre.avatar_image.attach(rattache)
    ailleurs = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(PNG), filename: "b.png", content_type: "image/png")
    ailleurs.update_columns(created_at: 30.days.ago)

    assert_no_difference -> { ActiveStorage::Blob.count } do
      ApiDirectUploadPurgeJob.perform_now
    end
    [ recent, rattache, ailleurs ].each { |b| assert ActiveStorage::Blob.exists?(b.id) }
  end
end
