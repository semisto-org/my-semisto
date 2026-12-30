require "test_helper"

# Demande Michael du 2026-09-02 : « le sélecteur d'album Immich doit afficher les
# albums classés par ordre alphabétique ».
#
# Immich rend ses albums dans l'ordre de SA base — ni alphabétique, ni stable.
# Un sélecteur de trente albums non triés se parcourt à l'œil, un par un.
#
# Le tri vit dans le CLIENT et non dans la vue : `albums` a plusieurs appelants
# (dont `album(id)`), et un tri posé dans un seul écran laisserait les autres
# dans le désordre au premier ajout de surface.
class ImmichClientTest < ActiveSupport::TestCase
  # Le client ne parle qu'à `get` ; on le remplace pour n'éprouver que le tri.
  class ClientDeSonde < ImmichClient
    def initialize(charge) = @charge = charge
    def get(_path) = @charge
  end

  test "les albums sortent triés par nom, casse et accents ignorés" do
    charge = [
      { "id" => "3", "albumName" => "Zinnia",     "assetCount" => 2 },
      { "id" => "1", "albumName" => "école",      "assetCount" => 5 },
      { "id" => "4", "albumName" => "Beauvechain", "assetCount" => 0 },
      { "id" => "2", "albumName" => "Élagage",    "assetCount" => 7 }
    ]

    names = ClientDeSonde.new(charge).albums.map { |a| a[:name] }

    # « école » avant « Élagage » : transliteration puis casse — sans elle, les
    # accents partiraient en fin de liste et la casse ferait deux paquets.
    assert_equal [ "Beauvechain", "école", "Élagage", "Zinnia" ], names
  end

  test "le tri ne perd ni l'identifiant ni le compte de médias" do
    charge = [ { "id" => "9", "albumName" => "Bar", "assetCount" => 12 },
               { "id" => "8", "albumName" => "Ana", "assetCount" => 3 } ]

    albums = ClientDeSonde.new(charge).albums

    assert_equal [ { id: "8", name: "Ana", count: 3 }, { id: "9", name: "Bar", count: 12 } ], albums
  end

  # ── ISC-928 (#1050) — LA PLAGE EST TOUJOURS BORNÉE ─────────────────────────
  #
  # Un `<video>` qui découvre `Accept-Ranges: bytes` demande souvent « bytes=0- »
  # — tout le fichier. Relayer ça, c'est charger une vidéo de drone ENTIÈRE dans
  # la mémoire de Puma pour une seule visite. On borne donc toujours à
  # `CHUNK_BYTES`, et le navigateur redemande la suite lui-même.
  test "une plage ouverte se borne à la tranche, une plage bornée reste bornée" do
    client = ImmichClient.new(url: "https://x.test", api_key: "k")
    tranche = ImmichClient::CHUNK_BYTES

    assert_equal "bytes=0-#{tranche - 1}", client.send(:bounded_range, "bytes=0-")
    assert_equal "bytes=0-#{tranche - 1}", client.send(:bounded_range, nil),
                 "sans en-tête Range, on demande quand même une tranche — jamais le fichier"
    assert_equal "bytes=1000-1999", client.send(:bounded_range, "bytes=1000-1999")
    assert_equal "bytes=#{tranche}-#{(2 * tranche) - 1}", client.send(:bounded_range, "bytes=#{tranche}-"),
                 "la tranche suivante part d'où le navigateur le demande"
    assert_equal "bytes=0-#{tranche - 1}", client.send(:bounded_range, "bytes=0-#{100 * tranche}"),
                 "une plage plus large que la tranche se REDUIT, elle ne l'élargit pas"
  end

  # `duration` existait dans `Media` depuis le premier jour et n'était lu nulle
  # part : rien ne distinguait un clip de 3 s d'un de 4 minutes.
  test "la durée d'Immich se lit en secondes, et une durée absente reste absente" do
    def media(duration)
      ImmichClient::Media.new(id: "1", kind: "VIDEO", duration: duration, taken_at: nil,
                              caption: nil, latitude: nil, longitude: nil)
    end

    assert_in_delta 83.45, media("00:01:23.450000").duration_seconds, 0.001
    assert_in_delta 3661.0, media("01:01:01.000000").duration_seconds, 0.001
    assert_nil media(nil).duration_seconds
    assert_nil media("").duration_seconds
    assert_nil media("00:00:00.000000").duration_seconds, "une durée nulle n'est pas une durée"
  end
end
