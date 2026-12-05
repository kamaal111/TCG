import { z } from 'zod';

export const ErrorResponseSchema = z
  .object({
    message: z.string().meta({ description: 'Error message' }),
    code: z.string().optional().meta({ description: 'Error code' }),
  })
  .meta({
    $id: 'ErrorResponse',
    title: 'Error Response',
    description: 'Error response containing error message and optional error code',
    example: { message: 'Card not found', code: 'CARD_NOT_FOUND' },
  });

const ValidationIssueSchema = z
  .object({
    code: z.string().meta({ description: 'Validation issue code', example: 'too_small' }),
    path: z.array(z.string()).meta({
      description: 'Path to the invalid field',
      example: ['cards', '0', 'purchases', '0', 'automatic_price_date'],
    }),
    message: z.string().meta({
      description: 'Validation issue message',
      example: 'Number must be greater than 0',
    }),
  })
  .loose();

export const ValidationErrorResponseSchema = z
  .object({
    message: z.string().meta({ description: 'Error message' }),
    code: z.string().optional().meta({ description: 'Error code' }),
    context: z
      .object({
        validations: z.array(ValidationIssueSchema).meta({
          description: 'Per-field validation issues',
        }),
      })
      .optional(),
  })
  .meta({
    $id: 'ValidationErrorResponse',
    title: 'Validation Error Response',
    description: 'Error response for invalid request payloads, optionally including field-level validation issues',
    example: {
      message: 'Invalid payload',
      code: 'INVALID_PAYLOAD',
      context: {
        validations: [
          { code: 'too_small', path: ['purchases', '0', 'quantity'], message: 'Number must be greater than 0' },
        ],
      },
    },
  });
