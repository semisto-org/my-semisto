require "test_helper"

class CardColumnTest < ActiveSupport::TestCase
  def col(kind) = CardColumn.new(kind: kind)

  test "restriction matrix splits rename-lock from structural-lock (ISC-121)" do
    # Rename lock — Not Now & Done only; Triage stays editable.
    assert col("triage").renamable?, "Triage must be renamable"
    assert col("normal").renamable?
    assert_not col("not_now").renamable?
    assert_not col("done").renamable?

    # Structural lock — archive/trash/on-hold/collapse are work-column only.
    assert col("normal").removable?
    assert col("normal").holdable?
    assert col("normal").collapsible?
    assert_not col("normal").system?

    %w[triage not_now done].each do |k|
      assert col(k).system?, "#{k} should be a system column"
      assert_not col(k).removable?, "#{k} must not be removable"
      assert_not col(k).holdable?, "#{k} must not be holdable"
      assert_not col(k).collapsible?, "#{k} must not be collapsible"
    end
  end

  test "color must come from the palette (ISC-131.2)" do
    assert CardColumn.new(kind: "normal", color: "green").valid?
    assert CardColumn.new(kind: "normal", color: nil).valid?
    assert_not CardColumn.new(kind: "normal", color: "mauve").valid?
  end

  test "non-renamable columns derive a localized display name (i18n)" do
    assert_equal I18n.t("card_columns.kinds.done"), col("done").display_name
    assert_equal I18n.t("card_columns.kinds.not_now"), col("not_now").display_name
  end

  # ISC-121 — la garde d'unicité vit sur la spine (le rattachement au tableau est
  # une donnée du Recording), donc elle se prouve en composant de vraies colonnes.
  class SystemKindUniquenessTest < ActiveSupport::TestCase
    setup do
      @user = users(:one)
      @project = Project.create!(hub: hubs(:wallonie), name: "Cercle IT", kind: "circle", creator: @user)
      @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    end

    def compose(kind, parent: @table)
      Recording.compose!(bucket: @project, creator: @user, parent: parent,
                         recordable: CardColumn.new(kind: kind), title: "Doublon")
    end

    test "un tableau refuse une SECONDE colonne système, quel que soit le genre" do
      %w[triage not_now done].each do |kind|
        error = assert_raises(ActiveRecord::RecordInvalid, "#{kind} en double aurait dû être refusé") { compose(kind) }
        assert_includes error.record.errors.details[:base].map { |d| d[:error] }, :card_column_system_kind_taken
      end
      # Le tableau garde exactement les quatre colonnes posées à l'installation.
      assert_equal 4, @table.children.where(recordable_type: "CardColumn").active.count
    end

    test "les colonnes de travail restent librement multipliables" do
      assert_difference -> { @table.children.where(recordable_type: "CardColumn").active.count }, 2 do
        compose("normal")
        compose("normal")
      end
    end

    test "déplacer une colonne système vers un tableau qui en a déjà une est refusé" do
      other = @project.install_tool!(kind: "card_table", name: "Second tableau", creator: @user).root_recording
      done = @table.children.where(recordable_type: "CardColumn").includes(:recordable).detect { |c| c.recordable.done? }

      assert_raises(ActiveRecord::RecordInvalid) { done.update!(parent: other) }
      assert_equal @table.id, done.reload.parent_id
    end

    # La garde ne se déclenche qu'à la création et au changement de parent : une
    # donnée déjà polluée (écrite avant le correctif) doit rester modifiable,
    # sinon réparer le tableau devient impossible depuis le tableau lui-même.
    test "une colonne système existante reste modifiable même si son tableau est pollué" do
      done = @table.children.where(recordable_type: "CardColumn").includes(:recordable).detect { |c| c.recordable.done? }
      duplicate = Recording.new(bucket: @project, creator: @user, parent: @table,
                              recordable: CardColumn.new(kind: "done"), title: "Terminé bis")
      duplicate.save!(validate: false) # simule la donnée écrite avant la garde

      assert done.update(position: 9), done.errors.full_messages.join(" / ")
    end
  end
end
