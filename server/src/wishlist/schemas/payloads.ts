import { PrintingSelectionSchema, validatePrintingSelection } from '../../card-pricing/schemas/responses.ts';

export const SaveWishlistPrintingSchema = PrintingSelectionSchema.superRefine(validatePrintingSelection);
