import { NextFunction, Request, Response } from 'express';
import { ZodSchema } from 'zod';

export function validateBody(schema: ZodSchema) {
  return (req: Request, res: Response, next: NextFunction): void => {
    const parsed = schema.safeParse(req.body);
    if (!parsed.success) {
      const flattened = parsed.error.flatten();
      const details: Record<string, string | string[]> = {};
      for (const [field, messages] of Object.entries(flattened.fieldErrors)) {
        if (Array.isArray(messages) && messages.length) details[field] = messages;
      }
      if (flattened.formErrors.length > 0) details.request = flattened.formErrors;
      res.status(400).json({ error: 'Validation error', message: 'Please check your filters and try again.', code: 'VALIDATION_ERROR', details });
      return;
    }
    req.body = parsed.data;
    next();
  };
}
