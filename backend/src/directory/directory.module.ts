import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database';
import { IdentityModule } from '../identity/identity.module';
import { DirectoryAccess, DirectoryReviewController, ManageDirectoryController } from './manage-directory.controller';
import { PublicDirectoryController } from './public-directory.controller';
import { ReferenceController } from './reference.controller';

@Module({
  imports: [DatabaseModule, IdentityModule],
  controllers: [PublicDirectoryController, ManageDirectoryController, DirectoryReviewController, ReferenceController],
  providers: [DirectoryAccess],
  exports: [DirectoryAccess],
})
export class DirectoryModule {}
