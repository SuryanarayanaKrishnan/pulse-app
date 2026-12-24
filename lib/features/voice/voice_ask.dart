/// Questions and app changes said by voice, answered and prepared by the same
/// rules and tools as Ask Pulse. A question changes nothing; a change is only
/// written down here and waits for a tap.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/ai_memory.dart';
import '../../core/ai/assistant_catalog.dart';
import '../../core/ai/assistant_providers.dart';
import '../../core/ai/assistant_quick.dart';
import '../../core/ai/assistant_tools.dart';
import '../../core/ai/ask_currency.dart';
import '../../core/engine/goals.dart';
import '../../core/engine/voice_command.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../data/goal_models.dart';
import '../../data/local/goal_store.dart' show newGoalId;
import '../../data/providers.dart';
import 'voice_actions.dart';

class VoiceAsking {
  VoiceAsking(this.container);
  final ProviderContainer container;

  /// Longer than any answer from the records takes; Ask Pulse shows its
  /// steps, so it is the better place to wait.
  static const _patience = Duration(seconds: 10);

  /// Rules first, so it needs no AI model. Ask Pulse, and changing the app
  /// by asking, are Pro features: without Pro, voice opens Ask Pulse, which
  /// says so, rather than answering around it.
  Future<VoiceOutcome> answer(String question) async {
    if (container.read(assistantAccessProvider) == AssistantAccess.needsPlus) {
      return VoiceHandOver(question);
    }
    String? screen;
    final checks = <String>[];
    final env = container.read(assistantEnvProvider)((s) => screen = s);
    AssistantTurn? turn;
    try {
      turn = await quickAnswer(
        question,
        env,
        now: AppClock.now(),
        onStep: (s) {
          if (!checks.contains(s)) checks.add(s);
        },
      ).timeout(_patience, onTimeout: () => null);
    } on Object catch (e) {
      debugPrint('voice answer failed: ${e.runtimeType}');
    }
    final to = screen;
    if (to != null) return VoiceOpens(to);
    if (turn == null) return VoiceHandOver(question);
    if (turn.proposals.isNotEmpty) return VoiceConfirm(turn.proposals);
    return VoiceAnswer(
      question,
      turn.say,
      card: turn.card,
      checks: checks,
      connectMail: turn.connectMail,
    );
  }

  /// A budget, a goal, a category or a rule. The sentence to confirm is
  /// written from the records; nothing is changed until [apply].
  Future<VoiceOutcome> change(VoiceCommand cmd) async {
    if (container.read(assistantAccessProvider) == AssistantAccess.needsPlus) {
      return VoiceHandOver(cmd.transcript);
    }
    final env = container.read(assistantEnvProvider)((_) {});
    final home = env.home.code;
    final name = cmd.changeName?.trim() ?? '';
    if ((cmd.changeWhat == 'budget' || cmd.changeWhat == 'goal') &&
        name.isNotEmpty) {
      if ((cmd.currency ?? home).toUpperCase() != home) {
        return VoiceNotDone(
          '${cmd.changeWhat == 'goal' ? 'Goals' : 'Budgets'} are kept in '
          '$home. Say the amount in $home.',
        );
      }
      if (cmd.amount == null || cmd.amount! <= 0) {
        return VoiceNeeds(cmd.asking(VoiceAsk.amount));
      }
    }
    try {
      if (name.isNotEmpty) {
        switch (cmd.changeWhat) {
          case 'budget':
            final p = await _tool(env, 'set_budget', {
              'category': name,
              'monthly': cmd.amount,
            });
            return VoiceConfirm([p], undo: await _budgetBefore(env, name));
          case 'category':
            final p = await _tool(env, 'create_category', {'name': name});
            return VoiceConfirm(
              [p],
              undo: () async {
                for (final c in await env.repo.categories()) {
                  if (c.label.toLowerCase() == name.toLowerCase()) {
                    await env.repo.setCategoryHidden(c.id, true);
                  }
                }
              },
            );
          case 'goal':
            return await _goal(cmd, name, home);
        }
      }
    } on ToolError catch (e) {
      if (e.message == 'category already exists') {
        return VoiceNotDone('You already have a “$name” category.');
      }
      // A category that is not there, for one: the words go to Ask Pulse.
    }
    // Rules, renames, subscriptions: Ask Pulse's own rules read the words.
    final turn = await quickAnswer(cmd.transcript, env, now: AppClock.now());
    if (turn != null && turn.proposals.isNotEmpty) {
      return VoiceConfirm(turn.proposals);
    }
    return VoiceHandOver(cmd.transcript);
  }

  Future<ProposedChange> _tool(
    AssistantEnv env,
    String tool,
    Map<String, Object?> args,
  ) async {
    final spec = assistantTools.firstWhere((t) => t.name == tool);
    final r = await inAskCurrency(
      env.home.code,
      () => spec.run(Args(args), env),
    );
    if (r is! ChangeResult) throw ToolError('nothing to change');
    return ProposedChange(tool, r.summary, r.apply);
  }

  /// Puts the category's budget back to what it is now.
  Future<VoiceStep?> _budgetBefore(AssistantEnv env, String name) async {
    final n = name.toLowerCase();
    final o = await env.repo.budgetOverview();
    for (final c in await env.repo.categories()) {
      if (c.id.toLowerCase() != n && c.label.toLowerCase() != n) continue;
      final was =
          o.lines.where((l) => l.category.id == c.id).firstOrNull?.planned ?? 0;
      return () => env.repo.setBudget(c, was);
    }
    return null;
  }

  /// Ask Pulse has no goal tool, so this one is written here, the same way:
  /// a sentence from the records first, then the goal service the Goals
  /// screen uses.
  Future<VoiceOutcome> _goal(VoiceCommand cmd, String name, String home) async {
    final goals = container.read(goalServiceProvider);
    final minor = (cmd.amount! * 100).round();
    final amount = Money.fmt(cmd.amount!, home);
    final had = (await goals.store.goals())
        .where((g) => g.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (had != null) {
      if (had.kind != GoalKind.save) return VoiceHandOver(cmd.transcript);
      return VoiceConfirm([
        ProposedChange(
          'set_goal',
          'Change the ${had.name} goal from '
              '${Money.fmt(had.targetMinor / 100, home)} to $amount',
          () => goals.save(had.copyWith(targetMinor: minor)),
        ),
      ], undo: () => goals.save(had));
    }
    final id = newGoalId();
    final title = '${name[0].toUpperCase()}${name.substring(1)}';
    return VoiceConfirm([
      ProposedChange(
        'add_goal',
        'Add a goal: $title, save $amount',
        () => goals.save(
          GoalRecord(
            id: id,
            name: title,
            kind: GoalKind.save,
            targetMinor: minor,
            createdAt: AppClock.now().toUtc(),
          ),
        ),
      ),
    ], undo: () => goals.delete(id));
  }

  /// The person said yes: applied in order, stopping at the first failure.
  Future<VoiceOutcome> apply(VoiceConfirm c) async {
    final memory = container.read(assistantEnvProvider)((_) {}).memory;
    var n = 0;
    try {
      for (final p in c.changes) {
        await p.apply();
        n++;
        try {
          await memory.add(MemoryKind.done, p.summary);
        } on Object {
          // Ask Pulse's memory is a courtesy; the change is made.
        }
      }
    } on Object catch (e) {
      debugPrint('voice change failed: ${e.runtimeType}');
      return VoiceNotDone(
        n == 0
            ? 'That did not work. Nothing changed.'
            : 'I made $n of ${c.changes.length} changes, then stopped.',
      );
    }
    return VoiceDone(
      title: 'Done',
      headline: c.changes.first.summary,
      lines: [for (final p in c.changes.skip(1)) p.summary],
      undo: c.undo,
    );
  }
}
