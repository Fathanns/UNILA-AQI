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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Konflik Perubahan Data',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            fontFamily: 'Inter',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              conflict.message,
              textAlign: TextAlign.justify,
              style: const TextStyle(
                fontSize: 14,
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
          ],
        ),
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(ConflictDialogAction.close),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Tutup',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(dialogContext)
                    .pop(ConflictDialogAction.reload),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text(
                  'Muat Ulang Data Terbaru',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}