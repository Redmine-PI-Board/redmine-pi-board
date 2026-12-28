# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The Features tab of the side panel.
class BoardFeaturesSystemTest < PiBoardSystemCase
  # The features panel sorts by priority, groups by project and filters
  # by planned state, and remembers the choice.
  def test_the_features_panel_sorts_groups_and_filters
    with_backlog_board do |board|
      low = board.feature(subject: 'Low feature', rank: 1000, priority: 'Low')
      high = board.feature(subject: 'High feature', rank: 2000, priority: 'High')
      board.task(parent: high, iteration: 1, team: 'Alpha')
      open_board(board)
      names = -> { all('#pi-board-features .pi-feature:not([hidden]) .pi-feature__select').map(&:text) }

      assert_equal ['Low feature', 'High feature'], names.call
      select 'Priority', from: 'pi-features-sort'
      assert_equal ['High feature', 'Low feature'], names.call
      # Highest first; Redmine derives a parent's priority from its open task (Normal) by default.
      assert_equal %w[Normal Low], all('#pi-features-priority option').drop(1).map(&:text)
      select 'Not broken down', from: 'pi-features-planned'
      assert_equal ['Low feature'], names.call
      check 'pi-features-group'
      assert_selector '#pi-board-features .pi-features__group', text: board.project.name

      visit current_url
      assert_equal 'priority', find('#pi-features-sort').value
      assert_equal ['Low feature'], names.call
      assert_equal [low.id, high.id].size, all('#pi-board-features .pi-feature', visible: :all).size
    end
  end

  # A browser that refuses to store anything (blocked site data, a full quota) still sorts and
  # shows every feature; the choice then lasts until the page is left.
  def test_the_features_panel_works_when_the_browser_refuses_to_store
    with_backlog_board do |board|
      board.feature(subject: 'Low feature', rank: 1000, priority: 'Low')
      board.feature(subject: 'High feature', rank: 2000, priority: 'High')
      open_board(board)
      names = -> { all('#pi-board-features .pi-feature:not([hidden]) .pi-feature__select').map(&:text) }
      execute_script("Storage.prototype.setItem = () => { throw new DOMException('Refused', 'QuotaExceededError'); }")

      select 'Priority', from: 'pi-features-sort'
      assert_equal ['High feature', 'Low feature'], names.call
    end
  end

  # With a priority field, the priorities are offered in their order and
  # "No priority" shows only the features without a value.
  def test_the_features_panel_filters_by_the_priority_field
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Feature priority', field_format: 'list', possible_values: %w[Must Should Could],
                                       is_for_all: true, tracker_ids: [2])
      board.feature(subject: 'Could feature', rank: 1000).update!(custom_field_values: { field.id.to_s => 'Could' })
      board.feature(subject: 'Must feature', rank: 2000).update!(custom_field_values: { field.id.to_s => 'Must' })
      board.feature(subject: 'Open feature', rank: 3000)
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_priority_field_id' => field.id.to_s)) do
        open_board(board)
        names = -> { all('#pi-board-features .pi-feature:not([hidden]) .pi-feature__select').map(&:text) }

        assert_equal ['Must', 'Could', 'No priority'], all('#pi-features-priority option').drop(1).map(&:text)
        select 'No priority', from: 'pi-features-priority'
        assert_equal ['Open feature'], names.call
        select 'Must', from: 'pi-features-priority'
        assert_equal ['Must feature'], names.call
      end
    end
  end

  # A long project name in the features panel's project filter
  # does not widen the side panel beyond its 22rem.
  def test_a_long_project_name_does_not_widen_the_side_panel
    with_backlog_board do |board|
      board.project.update!(name: "Product with a deliberately long name #{'x' * 120}")
      board.feature(subject: 'Login', rank: 1000)
      open_board(board)
      assert_selector '#pi-features-project option', text: 'Product with', visible: :all

      assert_operator evaluate_script("document.getElementById('pi-board-side').getBoundingClientRect().width"), :<=, 22 * 16 + 1
    end
  end

  # The features sit in a tab of the side panel, with a filter; the panel can be closed and opened again.
  def test_the_side_panel_filters_the_features_and_can_be_closed
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      open_board(board)
      assert_selector '#pi-board-side [role="tab"][aria-selected="true"]', text: 'Features'
      assert_selector '#pi-board-features .pi-feature'

      fill_in 'pi-side-feature-filter', with: 'zzzzqqqq'
      assert_no_selector '#pi-board-features .pi-feature'
      fill_in 'pi-side-feature-filter', with: ''
      assert_selector '#pi-board-features .pi-feature'

      find('.pi-side__close').click
      assert_no_selector '#pi-board-side'
      find('.pi-side-open').click
      assert_selector '#pi-board-side'
    end
  end

  # The filter matches a feature's number, PI and subject, not the texts of its buttons.
  def test_the_feature_filter_matches_number_and_subject_only
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      open_board(board)

      fill_in 'pi-side-feature-filter', with: 'break'
      assert_no_selector '#pi-board-features .pi-feature'
      fill_in 'pi-side-feature-filter', with: "##{feature.id} gipfeli"
      assert_selector '#pi-board-features .pi-feature', count: 1
    end
  end

  # "Add feature" lists the features found, each with its project and PI, and adds the one chosen to the PI.
  def test_add_feature_lists_the_features_found_and_adds_one
    with_backlog_board do |board|
      other = board.feature(subject: 'Gipfeli delivery', pi: nil)
      open_board(board)

      find('#pi-side-tab-unplanned').click
      find('.pi-backlog__add-feature').click
      within('#pi-board-add-feature') do
        fill_in 'pi-add-feature-query', with: 'delivery'
        find('.pi-add-feature__results li', text: "##{other.id} Gipfeli delivery").find('button.pi-add-feature__add').click
      end

      assert_no_selector '#pi-board-add-feature[open]'
      find('#pi-side-tab-features').click
      assert_selector '#pi-board-features .pi-feature__select', text: 'Gipfeli delivery'
    end
  end

  # "Remove from PI" sits in a menu on the feature in the Features tab, not in the backlog.
  def test_remove_from_pi_sits_in_a_menu_on_the_feature
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      open_board(board)

      assert_no_selector '.pi-backlog__remove-feature', visible: :all
      within('#pi-board-features') do
        find('.pi-feature__menu summary').click
        assert_selector '.pi-feature__remove'
      end
    end
  end

  # A change that gets no answer (the network is down) says what could not be changed.
  def test_a_change_of_a_feature_without_an_answer_names_the_feature
    with_backlog_board do |board|
      first = board.feature(subject: 'Gipfeli app', rank: 1)
      board.feature(subject: 'Gipfeli delivery', rank: 2)
      open_board(board)
      execute_script(<<~JS)
        const answer = window.fetch;
        window.fetch = (url, options = {}) => (options.method ? Promise.reject(new TypeError('offline')) : answer(url, options));
      JS

      find('#pi-side-tab-unplanned').click
      check 'pi-side-all-features'
      section = find('.pi-backlog')
      drag(find(".pi-backlog__feature[data-feature-id='#{first.id}'] .pi-backlog__head"), section, near: section, x: 0, y: box(section) + 50)
      assert_selector '.pi-board-message', text: I18n.t(:text_pi_board_feature_move_failed)

      find('#pi-side-tab-features').click
      within("#pi-board-features .pi-feature[data-feature-id='#{first.id}']") do
        find('.pi-feature__menu summary').click
        accept_confirm { find('.pi-feature__remove').click }
      end
      assert_selector '.pi-board-message', text: I18n.t(:text_pi_board_feature_pi_failed)
    end
  end

  # The swatch of a feature has the color of its cards. Selecting it dims the cards of other features
  # and those without one alike, whatever their color, and they stay readable; its own cards keep
  # their look, and a dimmed card can still be opened and moved.
  def test_dimmed_cards_stay_readable_alike_and_can_be_opened_and_moved
    with_backlog_board do |board|
      login = board.feature(subject: 'Login', rank: 1000)
      billing = board.feature(subject: 'Billing', rank: 2000)
      inside = board.task(parent: login, iteration: 1, team: 'Alpha', subject: 'Sign in')
      other = board.task(parent: billing, iteration: 1, team: 'Alpha', subject: 'Pay')
      loose = board.task(iteration: 1, team: 'Alpha', subject: 'Sweep')
      open_board(board)
      look = ->(task) { card(task).evaluate_script('[getComputedStyle(this).backgroundColor, getComputedStyle(this).color]') }
      swatch = find(".pi-feature[data-feature-id='#{login.id}'] .pi-feature__swatch")

      assert_equal card(inside).evaluate_script('getComputedStyle(this).borderLeftColor'),
                   swatch.evaluate_script('getComputedStyle(this).backgroundColor')
      own_text = look.call(inside).last
      find(".pi-feature[data-feature-id='#{login.id}'] .pi-feature__select").click
      assert_selector '#pi-board.pi-board--feature-selected'

      dimmed = [other, loose].map(&look)
      assert_equal 1, dimmed.uniq.size, 'the dimming does not depend on the feature color'
      assert_operator contrast(*dimmed.first), :>=, 4.5
      assert_not_equal dimmed.first.first, look.call(inside).first
      assert_equal own_text, look.call(inside).last

      card(other).find('.pi-card__subject').click
      assert_field 'pi-panel-subject', with: 'Pay'
      find('.pi-card-panel__close').click
      drag(other, ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-cell__cards")
      assert wait_for { other.reload.fixed_version_id == board.version(2).id }
    end
  end

  # The menu of a feature opens and works by keyboard. "Remove from PI" asks first, naming the tasks
  # planned in the PI, and takes the feature out of the PI without deleting an issue; a refusal says why.
  def test_remove_from_pi_works_by_keyboard_and_names_the_planned_tasks
    with_backlog_board do |board|
      login = board.feature(subject: 'Login', rank: 1000)
      billing = board.feature(subject: 'Billing', rank: 2000)
      board.task(parent: login, subject: 'Sign in', iteration: 1, team: 'Alpha')
      board.task(parent: login, subject: 'Still open')
      open_board(board)
      issues = Issue.count

      within("#pi-board-features .pi-feature[data-feature-id='#{login.id}']") do
        find('.pi-feature__menu summary').send_keys(:enter)
        assert_selector '.pi-feature__menu[open]'
        find(':focus').send_keys(:tab)
        assert_equal 'pi-feature__remove', evaluate_script('document.activeElement.className')
        question = accept_confirm { find(':focus').send_keys(:enter) }
        assert_includes question, 'Sign in'
        assert_not_includes question, 'Still open'
      end

      # Its task stays in the PI, so the feature stays listed, marked as one of no PI.
      assert_selector "#pi-board-features .pi-feature--spillover[data-feature-id='#{login.id}']"
      assert_predicate board.context.pi_of(login.reload), :blank?
      assert_equal issues, Issue.count

      billing.reload.update!(custom_field_values: { IssueCustomField.find_by!(name: 'PI').id.to_s => PiBoardBacklogBoard::OTHER_PI })
      within("#pi-board-features .pi-feature[data-feature-id='#{billing.id}']") do
        find('.pi-feature__menu summary').click
        accept_confirm { find('.pi-feature__remove').click }
      end
      assert_selector '.pi-board-message', text: I18n.t(:text_pi_board_not_found)
    end
  end

  # "New feature" creates a feature of the PI in the chosen project, with description and estimate.
  def test_new_feature_creates_a_feature_of_the_pi
    with_backlog_board do |board|
      open_board(board)

      find('#pi-side-tab-unplanned').click
      find('.pi-backlog__new-feature').click
      within('#pi-board-new-feature') do
        assert_equal board.project.id.to_s, find('#pi-new-feature-project').value
        fill_in 'pi-new-feature-subject', with: 'Pre-order'
        fill_in 'pi-new-feature-description', with: 'Order the day before'
        fill_in 'pi-new-feature-days', with: '3'
        click_button I18n.t(:label_pi_board_feature_create)
      end

      assert_no_selector '#pi-board-new-feature[open]'
      find('#pi-side-tab-features').click
      assert_selector '#pi-board-features .pi-feature__select', text: 'Pre-order'
      feature = Issue.find_by!(subject: 'Pre-order')
      assert_equal [board.project, 2, 'Order the day before', 24.0, PiBoardBacklogBoard::PI],
                   [feature.project, feature.tracker_id, feature.description, feature.estimated_hours, board.context.pi_of(feature)]
    end
  end

  # Sorting by project or priority keeps the rank within each, grouping keeps the sort within each
  # project, the filters combine with each other and with the text filter, nothing is changed in
  # Redmine, and the choice is kept per project through a refresh and a reload.
  def test_the_features_panel_sorts_groups_and_filters_together_and_per_project
    with_backlog_board do |board|
      with_settings(parent_issue_priority: 'independent') do
        board.project.update!(name: 'Zopf')
        brezel = Project.generate_with_parent!(board.project, name: 'Brezel')
        brezel.trackers = board.project.trackers
        zopf_low = board.feature(subject: 'Zopf low', rank: 1000, priority: 'Low')
        board.feature(subject: 'Brezel high', rank: 2000, priority: 'High').update!(project: brezel)
        zopf_high = board.feature(subject: 'Zopf high', rank: 3000, priority: 'High')
        board.feature(subject: 'Brezel low', rank: 4000, priority: 'Low').update!(project: brezel)
        board.task(parent: zopf_high, iteration: 1, team: 'Alpha')
        board.task(parent: zopf_low)
        open_board(board)
        shown = lambda do
          all('#pi-board-features .pi-features > li:not([hidden])').map do |item|
            item[:class].include?('pi-features__group') ? "[#{item.text}]" : item.find('.pi-feature__select').text
          end
        end
        unchanged = [Journal.count, Issue.maximum(:updated_on)]

        assert_equal ['Zopf low', 'Brezel high', 'Zopf high', 'Brezel low'], shown.call
        select 'Project', from: 'pi-features-sort'
        assert_equal ['Brezel high', 'Brezel low', 'Zopf low', 'Zopf high'], shown.call
        select 'Priority', from: 'pi-features-sort'
        assert_equal ['Brezel high', 'Zopf high', 'Zopf low', 'Brezel low'], shown.call
        check 'pi-features-group'
        assert_equal ['[Brezel]', 'Brezel high', 'Brezel low', '[Zopf]', 'Zopf high', 'Zopf low'], shown.call

        select 'Zopf', from: 'pi-features-project'
        assert_equal ['[Zopf]', 'Zopf high', 'Zopf low'], shown.call
        select 'High', from: 'pi-features-priority'
        assert_equal ['[Zopf]', 'Zopf high'], shown.call
        select 'All tasks in an iteration', from: 'pi-features-planned'
        assert_equal ['[Zopf]', 'Zopf high'], shown.call
        select 'Some tasks unplanned', from: 'pi-features-planned'
        assert_no_selector '#pi-board-features .pi-features > li:not([hidden])'
        select 'Planned or not', from: 'pi-features-planned'
        fill_in 'pi-side-feature-filter', with: 'low'
        assert_no_selector '#pi-board-features .pi-features > li:not([hidden])'
        fill_in 'pi-side-feature-filter', with: 'zopf'
        assert_equal ['[Zopf]', 'Zopf high'], shown.call
        assert_equal unchanged, [Journal.count, Issue.maximum(:updated_on)]

        zopf_low.reload.update!(subject: 'Zopf lower')
        refresh
        assert_selector '#pi-board-features .pi-feature__select', text: 'Zopf lower', visible: :all
        assert_equal ['priority', true], [find('#pi-features-sort').value, find('#pi-features-group').checked?]
        visit current_url
        assert_equal ['priority', true], [find('#pi-features-sort').value, find('#pi-features-group').checked?]
        assert_equal ['[Zopf]', 'Zopf high'], shown.call

        other = Project.generate!
        other.trackers = board.project.trackers
        other.enable_module!(:program_board)
        [1, 2].each { |number| Version.create!(project: other, name: board.version(number).name, effective_date: board.version(number).effective_date) }
        visit "/projects/#{other.identifier}/program_board?pi=#{PiBoardBacklogBoard::PI}"
        find('.pi-side-open').click # the panel's state is kept per project too
        assert_equal ['rank', false], [find('#pi-features-sort').value, find('#pi-features-group').checked?]
      end
    end
  end

  private

  # The contrast of two computed colors ("rgb(r, g, b)") as WCAG defines it.
  def contrast(*colors)
    light, dark = colors.map { |color| luminance(color) }.sort.reverse
    (light + 0.05) / (dark + 0.05)
  end

  def luminance(color)
    red, green, blue = color.scan(/\d+/).first(3).map { |c| c.to_i / 255.0 }
                            .map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
  end
end
