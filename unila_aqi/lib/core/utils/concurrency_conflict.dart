import 'package:flutter/material.dart';
import '../constants/colors.dart';
import 'helpers.dart';

/// Exception khusus saat backend mengembalikan 409 dengan kode
/// `CONCURRENT_EDIT_CONFLICT` (data telah diubah oleh admin lain).
class ConcurrentEditConflictException implements Exception {
  final String message;
  final Map<String, dynamic>? latestData;
  final String? editedBy;
  final DateTime? editedAt;

  const ConcurrentEditConflictException({
    required this.message,
    this.latestData,
    this.editedBy,
    this.editedAt,
  });

  static ConcurrentEditConflictException? tryFromResponse(
    int statusCode,
    dynamic parsedBody,
  ) {
    if (statusCode != 409 || parsedBody is! Map) return null;
    if (parsedBody['code']?.toString() != 'CONCURRENT_EDIT_CONFLICT') {
      return null;
    }

    final rawLatest = parsedBody['latestData'] ??
        parsedBody['data'] ??
        parsedBody['user'];
    Map<String, dynamic>? latestMap;
    if (rawLatest is Map<String, dynamic>) {
      latestMap = rawLatest;
    } else if (rawLatest is Map) {
      latestMap = Map<String, dynamic>.from(rawLatest);
    }

    final rawEditedBy = parsedBody['editedBy']?.toString().trim();
    final rawEditedAt = parsedBody['editedAt']?.toString();
    final parsedEditedAt =
        rawEditedAt != null ? DateTime.tryParse(rawEditedAt) : null;

    final rawMessage = parsedBody['message']?.toString().trim();
    return ConcurrentEditConflictException(
      message: (rawMessage != null && rawMessage.isNotEmpty)
          ? rawMessage
          : 'Data baru saja diubah oleh admin lain. Muat ulang data terbaru sebelum menyimpan perubahan.',
      latestData: latestMap,
      editedBy: (rawEditedBy != null && rawEditedBy.isNotEmpty)
          ? rawEditedBy
          : null,
      editedAt: parsedEditedAt,
    );
  }

  @override
  String toString() => message;
}

enum ConflictDialogAction { reload, close }

Future<ConflictDialogAction?> showConcurrentEditConflictDialog(
  BuildContext context, {
  required String entityLabel,
  required ConcurrentEditConflictException conflict,
}) {
  return showDialog<ConflictDialogAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final hasAuditInfo =
          (conflict.editedBy != null && conflict.editedBy!.isNotEmpty) ||
              conflict.editedAt != null;

      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.sync_problem_rounded,
                color: Colors.amber.shade900,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Konflik Perubahan Data',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  fontFamily: 'Inter',
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              conflict.message,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.45,
                fontFamily: 'Inter',
              ),
            ),
            if (hasAuditInfo) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (conflict.editedBy != null &&
                        conflict.editedBy!.isNotEmpty)
                      Text(
                        'Diubah oleh: ${conflict.editedBy}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                          fontFamily: 'Inter',
                        ),
                      ),
                    if (conflict.editedAt != null) ...[
                      if (conflict.editedBy != null &&
                          conflict.editedBy!.isNotEmpty)
                        const SizedBox(height: 4),
                      Text(
                        'Waktu: ${Helpers.formatLocalDateTimeFull(conflict.editedAt!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Pilih "Muat Ulang Data Terbaru" untuk memperbarui isi form $entityLabel ke versi server sebelum menyimpan lagi.',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.4,
                fontFamily: 'Inter',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
            ),
            onPressed: () =>
                Navigator.of(dialogContext).pop(ConflictDialogAction.close),
            child: const Text('Tutup'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () =>
                Navigator.of(dialogContext).pop(ConflictDialogAction.reload),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Muat Ulang Data Terbaru'),
          ),
        ],
      );
    },
  );
}
