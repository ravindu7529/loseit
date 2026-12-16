import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/recipe.dart';
import '../models/tracking.dart';
import '../services/assistant_service.dart';
import '../state/app_state.dart';
import '../widgets/ai_recipe_generator_sheet.dart';
import '../widgets/common.dart';
import 'recipe_details_screen.dart';

/// Chat with the nutrition assistant.
///
/// Answers come either from Claude (when an API key is configured) or
/// from the on-device engine grounded in the same 300-recipe dataset.
/// The status line in the header always says which is active.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = preset ?? _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    HapticFeedback.lightImpact();

    final state = context.read<AppState>();
    await state.sendChatMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: Motion.of(context, Motion.medium),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final messages = state.chat;
    final p = context.palette;
    final t = context.type;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      body: Column(
        children: [
          // ----- Header --------------------------------------------------
          Padding(
            padding: EdgeInsets.fromLTRB(
              Space.screen,
              MediaQuery.paddingOf(context).top + Space.s12,
              Space.screen,
              Space.s12,
            ),
            child: Row(
              children: [
                Container(
                  width: Space.touchTarget,
                  height: Space.touchTarget,
                  decoration: BoxDecoration(
                    color: p.ink,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.robot,
                    size: IconSizes.inline,
                    color: p.accent,
                  ),
                ),
                const SizedBox(width: Space.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Spice & Scale Assistant',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.headline,
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: Sizes.dot,
                            height: Sizes.dot,
                            margin: const EdgeInsets.only(right: Space.s8),
                            decoration: BoxDecoration(
                              color: state.assistantUsesLlm
                                  ? p.success
                                  : p.textTertiary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Text(
                            state.assistantUsesLlm
                                ? 'Claude enabled'
                                : 'Offline mode',
                            style: t.caption,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                CircleIconButton(
                  icon: AppIcons.sparkle,
                  tooltip: 'AI Recipe Generator',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    AiRecipeGeneratorSheet.show(context);
                  },
                ),
                if (messages.isNotEmpty) ...[
                  const SizedBox(width: Space.s8),
                  CircleIconButton(
                    icon: AppIcons.delete,
                    tooltip: 'Clear conversation',
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      state.clearChat();
                    },
                  ),
                ],
              ],
            ),
          ),

          Expanded(
            child: messages.isEmpty
                ? _Welcome(onPromptTap: _send)
                : ListView.builder(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(
                      Space.screen,
                      Space.s8,
                      Space.screen,
                      Space.s16,
                    ),
                    itemCount:
                        messages.length + (state.isAssistantThinking ? 1 : 0),
                    itemBuilder: (context, i) => i == messages.length
                        ? const Align(
                            alignment: Alignment.centerLeft,
                            child: _TypingIndicator(),
                          )
                        : _Bubble(message: messages[i], state: state),
                  ),
          ),

          // Suggestion chips
          if (messages.isNotEmpty && !state.isAssistantThinking)
            SizedBox(
              height: Sizes.thumb,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: Space.screenH,
                itemCount: AssistantService.starterPrompts.length,
                separatorBuilder: (_, _) => const SizedBox(width: Space.s8),
                itemBuilder: (context, i) {
                  final prompt = AssistantService.starterPrompts[i];
                  return Center(
                    child: TagChip(
                      label: prompt,
                      dense: true,
                      onTap: () => _send(prompt),
                    ),
                  );
                },
              ),
            ),

          // ----- Composer ------------------------------------------------
          Padding(
            padding: EdgeInsets.fromLTRB(
              Space.screen,
              Space.s8,
              Space.screen,
              keyboardOpen ? Space.s8 : navClearance(context) - Space.s20,
            ),
            child: _Composer(
              controller: _controller,
              onSend: _send,
              enabled: !state.isAssistantThinking,
            ),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.onSend,
    required this.enabled,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            enabled: enabled,
            style: context.type.body,
            decoration: const InputDecoration(
              hintText: 'Ask about ingredients or recipes',
            ),
          ),
        ),
        const SizedBox(width: Space.s8),
        Tooltip(
          message: 'Send',
          child: Pressable(
            onTap: enabled ? onSend : null,
            scale: 0.9,
            semanticLabel: 'Send message',
            excludeChildSemantics: true,
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.short),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: enabled ? p.ink : p.surfaceMuted,
                shape: BoxShape.circle,
              ),
              child: Icon(
                AppIcons.send,
                size: IconSizes.inline,
                color: enabled ? p.onInk : p.textTertiary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPromptTap});

  final ValueChanged<String> onPromptTap;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = context.type;
    final p = context.palette;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.s16,
        Space.screen,
        Space.s24,
      ),
      children: [
        StaggeredEntry(
          index: 0,
          child: SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kohomada!', style: t.title),
                const SizedBox(height: Space.s8),
                Text(
                  "I'm here to help you navigate your weight loss journey with "
                  'flavours you love. Your daily target is '
                  '${state.plan.dailyTargetKcal} kcal, with about '
                  '${state.plan.mealTarget('Lunch')} kcal for lunch and '
                  '${state.plan.mealTarget('Dinner')} kcal for dinner. '
                  "What's on your plate today?",
                  style: t.bodySecondary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.s12),
        StaggeredEntry(
          index: 1,
          child: SurfaceCard(
            onTap: () {
              HapticFeedback.lightImpact();
              AiRecipeGeneratorSheet.show(context);
            },
            semanticLabel: 'Invent a custom recipe',
            padding: const EdgeInsets.all(Space.s16),
            child: Row(
              children: [
                Container(
                  width: Space.touchTarget,
                  height: Space.touchTarget,
                  decoration: BoxDecoration(
                    color: p.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.sparkle,
                    size: IconSizes.inline,
                    color: p.onAccent,
                  ),
                ),
                const SizedBox(width: Space.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Invent a custom recipe',
                        style: t.body.copyWith(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: Space.s2),
                      Text(
                        'A new Sri Lankan dish for your pantry and macros.',
                        style: t.caption,
                      ),
                    ],
                  ),
                ),
                Icon(
                  AppIcons.chevron,
                  size: IconSizes.small,
                  color: p.textTertiary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.s24),
        Text('Try asking', style: t.labelSecondary),
        const SizedBox(height: Space.s12),
        for (var i = 0; i < AssistantService.starterPrompts.length; i++)
          StaggeredEntry(
            index: i + 2,
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.s8),
              child: _PromptRow(
                prompt: AssistantService.starterPrompts[i],
                onTap: () => onPromptTap(AssistantService.starterPrompts[i]),
              ),
            ),
          ),
      ],
    );
  }
}

class _PromptRow extends StatelessWidget {
  const _PromptRow({required this.prompt, required this.onTap});
  final String prompt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Ask: $prompt',
      excludeChildSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s16,
          vertical: Space.s12,
        ),
        constraints: const BoxConstraints(minHeight: Space.touchTarget),
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: p.hairline)),
        ),
        child: Row(
          children: [
            Expanded(child: Text(prompt, style: context.type.body)),
            Icon(
              AppIcons.forward,
              size: IconSizes.small,
              color: p.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.state});

  final ChatMessage message;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final isUser = message.role == ChatRole.user;
    final cited = message.citedRecipeIds
        .map(state.recipeById)
        .whereType<Recipe>()
        .toList();
    const r = Radii.bubble;
    const tail = Radii.bubbleTail;

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Semantics(
            label: isUser ? 'You said' : 'Assistant said',
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.78,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.s16,
                  vertical: Space.s12,
                ),
                decoration: BoxDecoration(
                  color: isUser ? p.ink : p.surface,
                  borderRadius: BorderRadius.only(
                    topLeft: r,
                    topRight: r,
                    bottomLeft: isUser ? r : tail,
                    bottomRight: isUser ? tail : r,
                  ),
                ),
                child: Text(
                  message.text,
                  style: t.body.copyWith(
                    color: isUser ? p.onInk : p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          if (!isUser && cited.isNotEmpty) ...[
            const SizedBox(height: Space.s8),
            Wrap(
              spacing: Space.s8,
              runSpacing: Space.s4,
              children: [
                for (final rc in cited)
                  TagChip(
                    label: rc.name,
                    dense: true,
                    icon: AppIcons.recipes,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RecipeDetailsScreen(recipe: rc),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _dotOpacity(int index) {
    final phase = (_controller.value * 3 - index) % 3;
    return phase < 1 ? 0.35 + phase * 0.65 : 0.35;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: 'Assistant is typing',
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.s12),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s16,
          vertical: 14,
        ),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.only(
            topLeft: Radii.bubble,
            topRight: Radii.bubble,
            bottomRight: Radii.bubble,
            bottomLeft: Radii.bubbleTail,
          ),
        ).copyWith(color: p.surface),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                Opacity(
                  opacity: _dotOpacity(i),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: p.textSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                if (i != 2) const SizedBox(width: Space.s4),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
