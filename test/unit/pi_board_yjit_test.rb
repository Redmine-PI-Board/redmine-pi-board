# frozen_string_literal: true

require_relative '../test_helper'

# PB-908: the setting "Speed up Ruby (YJIT)" turns YJIT on in the Redmine process.
class PiBoardYjitTest < ActiveSupport::TestCase
  def settings(value) = PiBoardSettings.new('yjit' => value)

  def test_off_by_default
    assert_not PiBoardSettings.new({}).yjit?
  end

  def test_nothing_happens_while_the_setting_is_off
    RubyVM::YJIT.expects(:enable).never
    PiBoardYjit.apply(settings('0'))
  end

  def test_the_setting_turns_yjit_on_once
    skip 'this Ruby has no YJIT' unless PiBoardYjit.available?
    RubyVM::YJIT.stubs(:enabled?).returns(false)
    RubyVM::YJIT.expects(:enable).once
    PiBoardYjit.apply(settings('1'))
  end

  def test_yjit_already_on_is_left_alone
    skip 'this Ruby has no YJIT' unless PiBoardYjit.available?
    RubyVM::YJIT.stubs(:enabled?).returns(true)
    RubyVM::YJIT.expects(:enable).never
    PiBoardYjit.apply(settings('1'))
  end

  def test_a_failure_is_logged_and_never_breaks_the_request
    skip 'this Ruby has no YJIT' unless PiBoardYjit.available?
    RubyVM::YJIT.stubs(:enabled?).returns(false)
    RubyVM::YJIT.stubs(:enable).raises(RuntimeError, 'no')
    Rails.logger.expects(:warn).with(includes('YJIT not turned on'))
    assert_nothing_raised { PiBoardYjit.apply(settings('1')) }
  end
end
