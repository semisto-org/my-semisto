require "test_helper"

class LinkPreview::ParserTest < ActiveSupport::TestCase
  test "Open Graph d'abord, image rendue absolue" do
    html = <<~HTML
      <html><head><title>Titre de repli</title>
      <meta property="og:title" content="Forêts comestibles">
      <meta property="og:description" content="  Planter   l'abondance. ">
      <meta property="og:site_name" content="Semisto">
      <meta property="og:image" content="/img/foret.jpg">
      </head></html>
    HTML
    meta = LinkPreview::Parser.new(html, base: "https://www.semisto.org/projets/").meta
    assert_equal "Forêts comestibles", meta[:title]
    assert_equal "Planter l'abondance.", meta[:description]
    assert_equal "Semisto", meta[:site_name]
    assert_equal "https://www.semisto.org/img/foret.jpg", meta[:image]
  end

  test "repli sur Twitter Card puis <title> et la meta description" do
    html = %(<title> La page </title><meta name="description" content="Résumé"><meta name="twitter:image" content="https://cdn.test/a.png">)
    meta = LinkPreview::Parser.new(html, base: "https://exemple.org/").meta
    assert_equal "La page", meta[:title]
    assert_equal "Résumé", meta[:description]
    assert_nil meta[:site_name]
    assert_equal "https://cdn.test/a.png", meta[:image]
  end

  test "une image en javascript: ou data: est ignorée, un titre trop long est coupé" do
    html = %(<meta property="og:title" content="#{"a" * 400}"><meta property="og:image" content="javascript:alert(1)">)
    meta = LinkPreview::Parser.new(html, base: "https://exemple.org/").meta
    assert_nil meta[:image]
    assert_equal 200, meta[:title].length
  end

  # designer.semisto.org : charset dans l'en-tête HTTP seulement, aucun
  # <meta charset> — Nokogiri lisait les octets en Latin-1 (« conÃ§ois »).
  test "des octets UTF-8 sans <meta charset> restent de l'UTF-8" do
    html = %(<title>Conçois ton jardin-forêt</title><meta name="description" content="Écoute ton terrain">).b
    meta = LinkPreview::Parser.new(html, base: "https://exemple.org/").meta
    assert_equal "Conçois ton jardin-forêt", meta[:title]
    assert_equal "Écoute ton terrain", meta[:description]
    meta = LinkPreview::Parser.new(html, base: "https://exemple.org/", charset: "utf-8").meta
    assert_equal "Conçois ton jardin-forêt", meta[:title]
  end

  test "un charset Latin-1 annoncé (en-tête ou <meta>) est respecté" do
    html = "<title>Conçois ton jardin-forêt</title>".encode("ISO-8859-1").b
    assert_equal "Conçois ton jardin-forêt", LinkPreview::Parser.new(html, base: "https://exemple.org/", charset: "iso-8859-1").meta[:title]
    avec_meta = (%(<meta charset="iso-8859-1">) + "<title>Forêt</title>".encode("ISO-8859-1")).b
    assert_equal "Forêt", LinkPreview::Parser.new(avec_meta, base: "https://exemple.org/").meta[:title]
    # Ni l'un ni l'autre, et pas de l'UTF-8 valide : repli Windows-1252.
    assert_equal "Conçois ton jardin-forêt", LinkPreview::Parser.new(html, base: "https://exemple.org/").meta[:title]
  end

  test "un charset inconnu dans l'en-tête ne casse rien" do
    html = "<title>Forêt</title>".b
    assert_equal "Forêt", LinkPreview::Parser.new(html, base: "https://exemple.org/", charset: "n-importe-quoi").meta[:title]
  end
end
