import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';
import 'package:surplus_share/core/shared/widgets/app_empty_state.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';

/// Debug-only Admin screen displaying captured `Logger` & `debugPrint` output
/// with level filters (`Error`, `Warning`, `Info`, `Debug`), text search,
/// copy, and clear actions.
class DebugLogViewerScreen extends ConsumerStatefulWidget {
  const new({this.buffer, super.key});

  final DebugLogBuffer? buffer;

  @override
  ConsumerState<DebugLogViewerScreen> createState() =>
      _DebugLogViewerScreenState();
}

class _DebugLogViewerScreenState extends ConsumerState<DebugLogViewerScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  DebugLogLevel? _selectedLevel;
  String _query = '';
  final Set<int> _expandedIds = <int>{};

  DebugLogBuffer get _buffer => widget.buffer ?? DebugLogBuffer.instance;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<DebugLogEntry> _filterEntries(List<DebugLogEntry> all) {
    final normalizedQuery = _query.trim().toLowerCase();
    return [
      for (final entry in all)
        if ((_selectedLevel == null || entry.level == _selectedLevel) &&
            (normalizedQuery.isEmpty ||
                entry.message.toLowerCase().contains(normalizedQuery) ||
                entry.source.toLowerCase().contains(normalizedQuery)))
          entry,
    ];
  }

  Future<void> _copyText(String text, String feedback) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ref.read(snackbarServiceProvider).showInfo(feedback);
  }

  static String _formatWibClock(DateTime utcTime) {
    final wib = AppFormatters.toWib(utcTime);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(wib.hour)}:${two(wib.minute)}:${two(wib.second)} WIB';
  }

  static String _levelLabel(DebugLogLevel level) => switch (level) {
    DebugLogLevel.error => 'Error',
    DebugLogLevel.warning => 'Warning',
    DebugLogLevel.info => 'Info',
    DebugLogLevel.debug => 'Debug',
  };

  static Color _levelColor(DebugLogLevel level, ColorScheme cs) =>
      switch (level) {
        DebugLogLevel.error => cs.error,
        DebugLogLevel.warning => cs.tertiary,
        DebugLogLevel.info => cs.primary,
        DebugLogLevel.debug => cs.onSurfaceVariant,
      };

  static Color _levelContainerColor(DebugLogLevel level, ColorScheme cs) =>
      switch (level) {
        DebugLogLevel.error => cs.errorContainer,
        DebugLogLevel.warning => cs.tertiaryContainer,
        DebugLogLevel.info => cs.primaryContainer,
        DebugLogLevel.debug => cs.surfaceContainerHighest,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return ListenableBuilder(
      listenable: _buffer,
      builder: (context, _) {
        final allEntries = _buffer.entries;
        final filtered = _filterEntries(allEntries);
        final counts = _buffer.levelCounts();
        final errorCount = counts[DebugLogLevel.error] ?? 0;
        final warningCount = counts[DebugLogLevel.warning] ?? 0;
        final infoCount = counts[DebugLogLevel.info] ?? 0;
        final debugCount = counts[DebugLogLevel.debug] ?? 0;

        return Scaffold(
          backgroundColor: colorScheme.surface,
          appBar: AppBar(
            backgroundColor: colorScheme.surface,
            title: const Text('Debug Log Console'),
            actions: [
              IconButton(
                key: const Key('debug_log_copy_all_button'),
                tooltip: 'Salin log terfilter',
                onPressed: filtered.isEmpty
                    ? null
                    : () {
                        final dump = filtered
                            .map(
                              (e) =>
                                  '[${_formatWibClock(e.timestamp)}] '
                                  '[${_levelLabel(e.level).toUpperCase()}] '
                                  '[${e.source}] ${e.message}',
                            )
                            .join('\n\n');
                        unawaited(
                          _copyText(
                            dump,
                            '${filtered.length} log disalin ke clipboard.',
                          ),
                        );
                      },
                icon: const Icon(Icons.copy_all_rounded),
              ),
              IconButton(
                key: const Key('debug_log_clear_button'),
                tooltip: 'Bersihkan semua log',
                onPressed: allEntries.isEmpty
                    ? null
                    : () {
                        _expandedIds.clear();
                        _buffer.clear();
                      },
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: TextField(
                  key: const Key('debug_log_search_field'),
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Cari pesan atau sumber log...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Hapus pencarian',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                    isDense: true,
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    FilterChip(
                      key: const Key('debug_log_filter_all'),
                      label: Text('Semua (${allEntries.length})'),
                      selected: _selectedLevel == null,
                      onSelected: (_) => setState(() => _selectedLevel = null),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    FilterChip(
                      key: const Key('debug_log_filter_error'),
                      label: Text('Error ($errorCount)'),
                      selected: _selectedLevel == DebugLogLevel.error,
                      selectedColor: colorScheme.errorContainer,
                      onSelected: (_) => setState(
                        () => _selectedLevel =
                            _selectedLevel == DebugLogLevel.error
                            ? null
                            : DebugLogLevel.error,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    FilterChip(
                      key: const Key('debug_log_filter_warning'),
                      label: Text('Warning ($warningCount)'),
                      selected: _selectedLevel == DebugLogLevel.warning,
                      selectedColor: colorScheme.tertiaryContainer,
                      onSelected: (_) => setState(
                        () => _selectedLevel =
                            _selectedLevel == DebugLogLevel.warning
                            ? null
                            : DebugLogLevel.warning,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    FilterChip(
                      key: const Key('debug_log_filter_info'),
                      label: Text('Info ($infoCount)'),
                      selected: _selectedLevel == DebugLogLevel.info,
                      selectedColor: colorScheme.primaryContainer,
                      onSelected: (_) => setState(
                        () => _selectedLevel =
                            _selectedLevel == DebugLogLevel.info
                            ? null
                            : DebugLogLevel.info,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    FilterChip(
                      key: const Key('debug_log_filter_debug'),
                      label: Text('Debug ($debugCount)'),
                      selected: _selectedLevel == DebugLogLevel.debug,
                      onSelected: (_) => setState(
                        () => _selectedLevel =
                            _selectedLevel == DebugLogLevel.debug
                            ? null
                            : DebugLogLevel.debug,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: filtered.isEmpty
                    ? const AppEmptyState(
                        icon: Icons.terminal_rounded,
                        title: 'Belum Ada Log',
                        subtitle:
                            'Output debug, info, warning, dan error pada '
                            'build debug akan muncul secara real-time di sini.',
                      )
                    : ListView.separated(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final entry = filtered[index];
                          final isExpanded = _expandedIds.contains(entry.id);
                          final badgeColor = _levelColor(
                            entry.level,
                            colorScheme,
                          );
                          final badgeBg = _levelContainerColor(
                            entry.level,
                            colorScheme,
                          );

                          return Card(
                            margin: EdgeInsets.zero,
                            elevation: 0,
                            color: colorScheme.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: AppRadius.circular(AppRadius.md),
                              side: BorderSide(
                                color: colorScheme.outlineVariant,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: AppRadius.circular(AppRadius.md),
                              onTap: () => setState(() {
                                if (!_expandedIds.add(entry.id)) {
                                  _expandedIds.remove(entry.id);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppSpacing.sm,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: badgeBg,
                                            borderRadius: AppRadius.circular(
                                              AppRadius.sm,
                                            ),
                                          ),
                                          child: Text(
                                            _levelLabel(entry.level)
                                                .toUpperCase(),
                                            style: textTheme.labelSmall
                                                ?.copyWith(
                                                  color: badgeColor,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                            entry.source,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.labelSmall
                                                ?.copyWith(
                                                  color: colorScheme
                                                      .onSurfaceVariant,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        Text(
                                          _formatWibClock(entry.timestamp),
                                          style: textTheme.labelSmall?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          onTap: () => unawaited(
                                            _copyText(
                                              entry.message,
                                              'Log disalin ke clipboard.',
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: Icon(
                                              Icons.copy_rounded,
                                              size: 16,
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      entry.message,
                                      maxLines: isExpanded ? null : 4,
                                      overflow: isExpanded
                                          ? TextOverflow.visible
                                          : TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        fontFamily: 'monospace',
                                        color: colorScheme.onSurface,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
