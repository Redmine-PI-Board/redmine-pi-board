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
      execute_script(<<~JS, find(".pi-backlog__feature[data-feature-id='#{first.id}'] .pi-backlog__head"), find('.pi-backlog'))
        const [head, section] = arguments;
        const data = new DataTransfer();
        const fire = (target, type) => target.dispatchEvent(new DragEvent(type, {
          bubbles: true, cancelable: true, dataTransfer: data, clientY: section.getBoundingClientRect().bottom + 50 }));
        fire(head, 'dragstart'); fire(section, 'dragover'); fire(section, 'drop'); fire(head, 'dragend');
      JS
      assert_selector '.pi-board-message', text: I18n.t(:text_pi_board_feature_move_failed)

      find('#pi-side-tab-features').click
      within("#pi-board-features .pi-feature[data-feature-id='#{first.id}']") do
        find('.pi-feature__menu summary').click
        accept_confirm { find('.pi-feature__remove').click }
      end
      assert_selector '.pi-board-message', text: I18n.t(:text_pi_board_feature_pi_failed)
    end
  end
end
