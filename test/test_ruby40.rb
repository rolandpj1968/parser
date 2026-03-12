# encoding: utf-8
# frozen_string_literal: true

require 'helper'
require 'parse_helper'

Parser::Builders::Default.modernize

# Tests for Parser::Ruby40 — Frozone fork additions.
#
# Ruby 4.0 lifts the upstream restriction that banned endless-method
# syntax for setter-named methods (def foo=(...) = expr and
# def []=(k, v) = expr).  These tests verify:
#
#   1. Instance setter:  def foo=(v) = expr
#   2. Singleton setter: def obj.foo=(v) = expr
#   3. Index setter:     def []=(k, v) = expr
#   4. Singleton index:  def obj.[]=(k, v) = expr
#   5. rescue modifier works with setter endless defs
#
# Compliance: Parser::Ruby40 must produce the same s-expression as
# Prism::Translation::Parser40 for all of the above.  The DualParser
# harness in Frozone is the authoritative conformance suite.

class TestRuby40 < Minitest::Test
  include ParseHelper

  ONLY_4_0 = %w(4.0)

  def parser_for_ruby_version(version)
    parser = super
    parser.diagnostics.all_errors_are_fatal = true
    %w(foo bar baz obj).each { |v| parser.static_env.declare(v) }
    parser
  end

  # def foo=(v) = expr
  def test_endless_instance_setter
    assert_parses(
      s(:def, :foo=,
        s(:args, s(:arg, :v)),
        s(:lvar, :v)),
      %q{def foo=(v) = v},
      %q{~~~ keyword
        |    ~~~~ name
        |            ^ assignment
        |! end
        |~~~~~~~~~~~~~~~ expression},
      ONLY_4_0)
  end

  # def obj.foo=(v) = expr
  def test_endless_singleton_setter
    assert_parses(
      s(:defs,
        s(:lvar, :obj), :foo=,
        s(:args, s(:arg, :v)),
        s(:lvar, :v)),
      %q{def obj.foo=(v) = v},
      %q{~~~ keyword
        |       ^ operator
        |        ~~~~ name
        |                ^ assignment
        |! end
        |~~~~~~~~~~~~~~~~~~~ expression},
      ONLY_4_0)
  end

  # def []=(k, v) = expr
  def test_endless_index_setter
    assert_parses(
      s(:def, :[]=,
        s(:args, s(:arg, :k), s(:arg, :v)),
        s(:lvar, :v)),
      %q{def []=(k, v) = v},
      %q{~~~ keyword
        |    ~~~ name
        |              ^ assignment
        |! end
        |~~~~~~~~~~~~~~~~~ expression},
      ONLY_4_0)
  end

  # def obj.[]=(k, v) = expr
  def test_endless_singleton_index_setter
    assert_parses(
      s(:defs,
        s(:lvar, :obj), :[]=,
        s(:args, s(:arg, :k), s(:arg, :v)),
        s(:lvar, :v)),
      %q{def obj.[]=(k, v) = v},
      %q{~~~ keyword
        |       ^ operator
        |        ~~~ name
        |                  ^ assignment
        |! end
        |~~~~~~~~~~~~~~~~~~~~~ expression},
      ONLY_4_0)
  end

  # return inside class << self in a method returns from the method (Ruby 4.0 fix)
  def test_return_in_sclass_in_def
    assert_parses(
      s(:def, :foo,
        s(:args),
        s(:sclass,
          s(:self),
          s(:return, s(:sym, :inner)))),
      %q{def foo; class << self; return :inner; end; end},
      %q{},
      ONLY_4_0)
  end

  # yield inside class << self is always a SyntaxError (no block access across class boundary)
  def test_yield_in_sclass_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'class << obj; yield; end')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # yield inside class << self even when in a method is a SyntaxError
  def test_yield_in_sclass_in_def_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'def foo; class << self; yield; end; end')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # trailing comma |a, | in block params emits anonymous restarg to signal auto-splat
  def test_block_trailing_comma_emits_implicit_rest
    assert_parses(
      s(:block,
        s(:send, nil, :foo),
        s(:args,
          s(:arg, :a),
          s(:restarg)),
        nil),
      %q{foo {|a, | }},
      %q{},
      ONLY_4_0)
  end

  # without trailing comma, single arg has no restarg
  def test_block_single_arg_no_trailing_comma
    assert_parses(
      s(:block,
        s(:send, nil, :foo),
        s(:args,
          s(:procarg0,
            s(:arg, :a))),
        nil),
      %q{foo {|a| }},
      %q{},
      ONLY_4_0)
  end

  # yield inside a regular class body is a SyntaxError
  def test_yield_in_class_body_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'class Foo; yield; end')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # yield inside a method inside a class is fine
  def test_yield_in_method_in_class_is_ok
    assert_parses(
      s(:class,
        s(:const, nil, :Foo), nil,
        s(:def, :bar, s(:args), s(:yield))),
      %q{class Foo; def bar; yield; end; end},
      %q{},
      ONLY_4_0)
  end

  # return at top level of sclass (outside method) is still an error on 3.4 and below
  def test_return_in_sclass_outside_def_is_error
    with_versions(%w(3.4)) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'class << obj; return; end')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # block arg in index assignment is SyntaxError (Ruby 3.4+)
  def test_block_arg_in_index_assignment_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'a[0, &block] = 1')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # keyword arg in index assignment is SyntaxError (Ruby 3.4+)
  def test_keyword_arg_in_index_assignment_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'a[1, b: 2] = 3')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # block arg in op-assignment index is SyntaxError (Ruby 3.4+)
  def test_block_arg_in_index_op_assignment_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'a[0, &block] += 1')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # keyword arg in op-assignment index is SyntaxError (Ruby 3.4+)
  def test_keyword_arg_in_index_op_assignment_is_error
    with_versions(ONLY_4_0) do |_version, parser|
      source_file = Parser::Source::Buffer.new('(test)', source: 'a[1, b: 2] += 3')
      assert_raises(Parser::SyntaxError) { parser.parse(source_file) }
    end
  end

  # rescue modifier works
  def test_endless_setter_with_rescue_mod
    assert_parses(
      s(:def, :foo=,
        s(:args, s(:arg, :v)),
        s(:rescue,
          s(:lvar, :v),
          s(:resbody, nil, nil, s(:nil)),
          nil)),
      %q{def foo=(v) = v rescue nil},
      %q{},
      ONLY_4_0)
  end
end
